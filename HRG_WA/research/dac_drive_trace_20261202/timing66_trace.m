function timing66_trace(project,folder)
% 第66号：同一噪声、镜像初角下逐物理拍对照两种 DAC，保存紧凑的逐帧追踪。
% 正式目录 research/dac_drive_trace_20261202，直接调用 timing66_trace 即可复算。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
prior=fullfile(project,'research','zero_angle_attribution_20261201');
if isfolder(prior),addpath(prior,'-end');end
assert(~isempty(which('timing65_setup')),'请先部署第65号共享配置。');
cal=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
s=struct('offset_16',[0 8],'frame_rate_Hz',1700,'windows_s',[.08 .24 .48],'frames',6800);
seeds=[90172651 92815657 94923709];angles=[32.578125 57.421875];speeds=[0 .01 -.01];
report=struct('revision',66,'angles_deg',angles,'speeds_mrad_s',speeds,'seeds',seeds, ...
    'split_Hz',.05,'adc_bits',16,'dac_bits',[14 16],'settings',s,'D',cal.D,'Z',cal.Z, ...
    'tail_frame0',[5100 6800],'angle_difference_rad_threshold',1e-12,'raw_difference_V_threshold',1e-12);
pairs=cell(1,numel(angles)*numel(speeds));index=0;
for beta=angles
    for speed=speeds
        index=index+1;[a,K]=timing65_setup(project,s,beta,.05,speed,seeds);b=a;
        b.dacStep=a.dacStep/4;b.p.dac_bits=16;
        assert(a.n==800 && a.frame==3200 && abs(1/a.Ts-5440000)<1e-7 && a.adcStep==2/65536);
        assert(a.p.dac_bits==14 && a.dacStep==4*b.dacStep && a.dacMin==b.dacMin && a.dacMax==b.dacMax);
        if index==1
            stream=adc55_stream(a);report.frame_ticks=a.frame;report.drive_ticks=a.n;
            report.clock_Hz=1/a.Ts;report.valid_start_tick0=a.validStart;report.valid_end_tick0_exclusive=a.validEnd;
            report.adc_latency_ticks=a.adcLatency;report.dac_steps_V=[a.dacStep b.dacStep];
            report.adc_step_V=a.adcStep;report.rails_V=[a.adcMin a.adcMax a.dacMin a.dacMax];report.B=a.B;
            report.noise_V=a.p.adc_noise_rms;report.dither_LSB=a.p.adc_dither_lsb_rms;
            report.split_calibration=a.splitCalibration;report.carrier_first_cos_sin=K.drive(1,:);
        end
        % 同一 stream 用于两档及所有反向、镜像实验。以下 raw、code 全部由原闭环内实际采样得到。
        ki=ones(s.frames,1);
        [fa,sta,ca]=adc55_fast_run(a,K,stream,true,ki,true);
        [fb,stb,cb]=adc55_fast_run(b,K,stream,true,ki,true);
        assert(isequal(fa(:,1),fb(:,1)) && all(fa(:,[5:8 10])==1,'all') && all(fb(:,[5:8 10])==1,'all'));
        assert(~any([sta.adc_clip_ticks sta.dac_clip_ticks stb.adc_clip_ticks stb.dac_clip_ticks]));
        [observed,names,tail]=observe(a,s,cal,fa,fb);
        [drive,driveNames,first]=compare_samples(a,b,K,ca,cb,s.frames);
        first=observe_first(first,a,fa,fb);
        assert(first.drive_physical.tick0<=first.raw_command.tick0 && first.drive_physical.tick0<=first.adc_code.tick0);
        file=sprintf('timing66_pair%02d.csv',index);
        % 17 位有效数字供 IEEE 双精度往返，零基帧号、物理时钟及状态发布时间分别存放。
        frame0=(0:s.frames-1)';write_csv(folder,file, ...
            ['frame0','drive_tick0','drive_t_s','publish_tick0','publish_t_s',names,driveNames], ...
            [frame0,frame0*a.frame,frame0*a.frame*a.Ts,frame0*a.frame+a.validEnd+a.adcLatency,fa(:,1),observed,drive]);
        pairs{index}=struct('csv',[file '.gz'],'beta_deg',beta,'speed_mrad_s',speed,'first',first,'tail',tail, ...
            'min_adc_margin_V',[sta.min_margin_V stb.min_margin_V], 'clip_ticks',[sta.adc_clip_ticks sta.dac_clip_ticks stb.adc_clip_ticks stb.dac_clip_ticks]);
        if speed==0
            % 同一闭环命令分别装入两种量化器，固定驱动序列后独立推进机械，分辨直接影响和闭环累积。
            pairs{index}.crossplay={replay66_mechanics(a,K,ca.dac_input_V,fa(:,2),14), ...
                replay66_mechanics(b,K,cb.dac_input_V,fb(:,2),16)};
        else
            pairs{index}.crossplay={};
        end
        clear ca cb
        fprintf('pair %d/6, beta %.6f, speed %+.3f, first DAC tick %d, tail 240 ms %+.9f / %+.9f\n', ...
            index,beta,speed,first.drive_physical.tick0,tail(1).mean_rates_mrad_s(2),tail(2).mean_rates_mrad_s(2));
    end
end
report.pairs=[pairs{:}];tmp=[tempname(folder) '.json'];fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(report));clear guard
[ok,msg]=movefile(tmp,fullfile(folder,'timing66_trace.json'),'f');assert(ok,msg);
end

function [out,names,tail]=observe(c,s,cal,fa,fb)
% 输出三个独立观测面及导航积分的逐帧值。三窗候选、原第62号四个方向门均不重定标。
fs={fa,fb};bits=[14 16];out=[];names={};dt=c.frame*c.Ts;
for k=1:2
    f=fs{k};ok=all(f(:,[5:8 10])==1,2);angle=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
    [r,ready]=timing59_rates(f(:,1),angle,ok,dt,s.windows_s);
    [~,direction]=timing62_release(r,ready,cal.D(:)',cal.Z);
    cols={'mech_az4_rad','cv_az4_rad','digital_az4_rad','raw_body_rad','corrected_body_rad','valid', ...
        'r80','r240','r480','d240_5','d480_5','d240_2p5','d480_2p5'};
    names=[names,strcat(sprintf('b%d_',bits(k)),cols)];out=[out f(:,[2 3 4 9]) angle ok r direction]; %#ok<AGROW>
    use=5101:6800;assert(all(ready(use,:),'all'));tail(k)=struct('bits',bits(k), ...
        'mean_rates_mrad_s',mean(r(use,:),1),'positive',sum(direction(use,:)>0),'negative',sum(direction(use,:)<0)); %#ok<AGROW>
end
end

function [out,names,first]=compare_samples(a,b,K,ca,cb,nf)
% 每帧都从完整实际 800 拍计算基波余弦/正弦投影与 RMS。另存物理首拍的两轴原始命令、码和电压。
% 在 14 位闭环的同一命令上重算 16 位电压，可将两条实际轨道之差精确分解成直接重量化项和反馈命令项。
axes={'x','y'};lanes={'xc','xs','yc','ys'};names={};
for bits=[14 16]
    head=sprintf('b%d_',bits);
    for p={'sample_raw_V_','sample_code_','sample_delivered_V_','sample_err_V_','rms_err_V_'}
        names=[names,strcat([head p{1}],axes)]; %#ok<AGROW>
    end
    for p={'raw_iq_V_','delivered_iq_V_','err_iq_V_'}
        names=[names,strcat([head p{1}],lanes)]; %#ok<AGROW>
    end
end
for p={'direct_iq_V_','feedback_iq_V_','total_iq_V_'}
    names=[names,strcat(p{1},lanes)]; %#ok<AGROW>
end
for p={'direct_rms_V_','feedback_rms_V_','total_rms_V_','cross_mean_V2_'}
    names=[names,strcat(p{1},axes)]; %#ok<AGROW>
end
out=zeros(nf,numel(names));first=struct();P=(2/a.n)*K.drive';
assert(norm(P*K.drive-eye(2),'fro')<1e-13);
for j=1:nf
    ix=(j-1)*a.n+(1:a.n);ra=ca.dac_input_V(ix,:);rb=cb.dac_input_V(ix,:);
    ka=ca.dac(ix,:);kb=cb.dac(ix,:);ua=ka*a.dacStep;ub=kb*b.dacStep;
    assert(isequal(ua,quant(ra,a)) && isequal(ub,quant(rb,b)));
    % 正负电压轨固定，两档实际码必须先各乘其 LSB，再相减；零附近的正负半 LSB 按 MATLAB round 处理。
    same=quant(ra,b);direct=same-ua;feedback=ub-same;total=ub-ua;
    assert(isequal(direct+feedback,total));
    out(j,:)=[arm(ra,ka,ua,P) arm(rb,kb,ub,P) iq(P,direct) iq(P,feedback) iq(P,total) ...
        rms2(direct) rms2(feedback) rms2(total) mean(direct.*feedback,1)];
    if ~isfield(first,'drive_physical')
        t=find(any(ua~=ub,2),1);
        if ~isempty(t)
            first.drive_physical=drive_event(a,j,t,ra,rb,ka,kb,ua,ub);
            % 以压缩的同值帧数和当前帧精确前缀覆盖首差之前所有驱动拍。闭环启动零驱动时跳过长串零。
            prev=(j-1)*a.n;first.drive_physical.equal_prior_drive_samples=prev+t-1;
            first.drive_physical.max_earlier_voltage_delta_V=max([0;abs(reshape(ua(1:t-1,:)-ub(1:t-1,:),[],1))]);
            first.drive_physical.prefix_raw14_V=ra(1:t,:);first.drive_physical.prefix_raw16_V=rb(1:t,:);
            first.drive_physical.prefix_code14=ka(1:t,:);first.drive_physical.prefix_code16=kb(1:t,:);
        end
    end
    if ~isfield(first,'raw_command')
        t=find(any(abs(ra-rb)>1e-12,2),1);if ~isempty(t),first.raw_command=drive_event(a,j,t,ra,rb,ka,kb,ua,ub);end
    end
    if ~isfield(first,'feedback_physical')
        t=find(any(feedback~=0,2),1);if ~isempty(t),first.feedback_physical=drive_event(a,j,t,ra,rb,ka,kb,ua,ub);end
    end
    if ~isfield(first,'adc_input') || ~isfield(first,'adc_code')
        aa=ca.adc_input_V(ix,:);ab=cb.adc_input_V(ix,:);da=ca.adc(ix,:);db=cb.adc(ix,:);
        if ~isfield(first,'adc_input')
            t=find(any(abs(aa-ab)>1e-12,2),1);if ~isempty(t),first.adc_input=adc_event(a,j,t,aa,ab,da,db,false);end
        end
        if ~isfield(first,'adc_code')
            t=find(any(da~=db,2),1);if ~isempty(t),first.adc_code=adc_event(a,j,t,aa,ab,da,db,true);end
        end
    end
end
assert(numel(fieldnames(first))==5);
end

function row=arm(raw,code,u,P)
% 投影顺序 X余弦/X正弦/Y余弦/Y正弦，误差定义为实际电压减去原始命令。
e=u-raw;row=[raw(1,:) code(1,:) u(1,:) e(1,:) rms2(e) iq(P,raw) iq(P,u) iq(P,e)];
end

function p=iq(P,u)
p=reshape(P*u,1,[]);
end

function v=rms2(x)
v=sqrt(mean(x.^2,1));
end

function v=quant(raw,c)
v=min(c.dacMax,max(c.dacMin,round(raw/c.dacStep)*c.dacStep));
end

function e=drive_event(c,j,t,ra,rb,ka,kb,ua,ub)
% 含此前所有完整物理拍的精确比较；同一拍两个轴均记录，便于独立判定究竟哪个轴先变。
f=j-1;slot=t-1;tick=f*c.frame+slot;e=struct('frame0',f,'slot0',slot,'tick0',tick,'t_s',tick*c.Ts, ...
    'raw14_V',ra(t,:),'raw16_V',rb(t,:),'code14',ka(t,:),'code16',kb(t,:), ...
    'delivered14_V',ua(t,:),'delivered16_V',ub(t,:),'err14_V',ua(t,:)-ra(t,:),'err16_V',ub(t,:)-rb(t,:));
end

function e=adc_event(c,j,t,aa,ab,da,db,codeMode)
% ADC 输出码的来源时间：X 在名义采样边缘、Y 晚半拍，同时给出各轴实际孔径时戳。
f=j-1;slot=c.validStart+t-1;tick=f*c.frame+slot;
if codeMode,difference=da(t,:)~=db(t,:);else,difference=abs(aa(t,:)-ab(t,:))>1e-12;end
axis=find(difference,1);e=struct('frame0',f,'slot0',slot,'tick0',tick,'t_s',tick*c.Ts, ...
    'aperture_t_s',(tick+[0 .5])*c.Ts,'first_axis',axis,'first_aperture_t_s',(tick+(axis-1)*.5)*c.Ts, ...
    'raw14_V',aa(t,:),'raw16_V',ab(t,:),'code14',da(t,:),'code16',db(t,:));
end

function e=observe_first(e,c,a,b)
% 机械和 C/V 量为整窗提取的相位，仅报告首次可辨的帧发布时间，不解释为机械状态开始改变的时刻。
labels={'mech','cv','digital'};
for i=1:3
    delta=atan2(sin(b(:,i+1)-a(:,i+1)),cos(b(:,i+1)-a(:,i+1)));j=find(abs(delta)>1e-12,1);assert(~isempty(j));
    tick=(j-1)*c.frame+c.validEnd+c.adcLatency;e.(labels{i})=struct('frame0',j-1,'tick0',tick,'t_s',a(j,1), ...
        'az4_14_rad',a(j,i+1),'az4_16_rad',b(j,i+1),'wrapped_delta_rad',delta(j));
end
end

function write_csv(folder,file,names,data)
% 原子替换单个压缩 CSV。中途退出仅影响临时写入；每个配对可独立打开和复核。
assert(numel(names)==size(data,2));tmp=[tempname(folder) '.csv'];fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',strjoin(names,','));
fmt=[repmat('%.17g,',1,numel(names)-1) '%.17g\n'];fprintf(fid,fmt,data');clear guard
gz=gzip(tmp);[ok,msg]=movefile(gz{1},fullfile(folder,[file '.gz']),'f');assert(ok,msg);delete(tmp);
end
