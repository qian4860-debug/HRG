function timing69_sweep(project,folder,workers,groups)
% 第69号：在原五电极共享闭环内改变ADC输入噪声、量程与驱动传递，固定时序和方向门。
% 每个组号对应一种试验和一个种子。1..3先选参，4..6独立验证，7..9接口压力，10..12另批验证20 µV。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=0
    groups (1,:) double {mustBeInteger,mustBeInRange(groups,1,12)}=1:12
end
research=fullfile(project,'research');
addpath(fullfile(research,'zero_angle_attribution_20261201'),fullfile(research,'bp_nsd_drive_20261203'),'-end');
p=jsondecode(fileread(fullfile(folder,'timing69_protocol.json')));
follow=jsondecode(fileread(fullfile(folder,'timing69_followup.json')));
s=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));
assert(s.frames==p.frames && s.frame_rate_Hz==p.frame_Hz);
if workers>0 && isempty(gcp('nocreate')),parpool('Threads',workers);end
lastAngles=[];
for group=groups
    started=tic;rep=mod(group-1,3)+1;angles=p.archived_angles_deg;seed=p.archived_seeds(rep,:);
    if group>3 && group<=6,angles=p.validation_angles_deg;seed=p.validation_seeds(rep,:);end
    if group>=10,angles=follow.angles_deg;seed=follow.seeds(rep,:);end
    % 配置与路径在主线程解析，所有同种子工况共用同一份按物理拍生成的扰动。
    if ~isequal(lastAngles,angles)
        configs={};kernels={};points=[];
        for beta=angles(:)'
            for truth=p.truth_mrad_s(:)'
                [c,K]=timing65_setup(project,s,beta,p.split_Hz,truth,seed);
                configs{end+1}=c;kernels{end+1}=K;points(end+1,:)=[beta truth]; %#ok<AGROW>
            end
        end
        lastAngles=angles;
    end
    % 机电矩阵仅依赖初角、真实速率和固定配置。每个种子的四路扰动按物理拍重新生成。
    for k=1:numel(configs)
        configs{k}.p.noise_seed=seed(1);
        configs{k}.p.adc_dither_seeds=seed(2:3)';
    end
    c=configs{1};
    assert(c.adcStep==2/2^16 && c.adcMin==-1 && c.adcMax==1-c.adcStep);
    arms=conditions(group,folder,p,follow);stream=adc55_stream(c);
    n=numel(configs)*size(arms,1);rows=cell(n,1);phase=zeros(p.frames,n);
    fprintf('Group %d: %d runs, setup %.1f s.\n',group,n,toc(started));
    parfor (i=1:n,workers)
        k=1+floor((i-1)/size(arms,1));a=arms(1+mod(i-1,size(arms,1)),:);
        [rows{i},phase(:,i)]=one_run(configs{k},kernels{k},stream,points(k,:),a,s,cal,p);
    end
    clear stream
    result=struct('group',group,'seed',seed,'B',c.B,'weights',c.splitCalibration(:,2), ...
        'D',cal.D,'Z',cal.Z,'rows',[rows{:}]);
    prefix=fullfile(folder,sprintf('timing69_group%d',group));
    % 小端双精度矩阵按轨迹存储。JSON保留判决计数，浮点轨迹供独立复算和第68号回归。
    tmp=tempname(folder);fid=fopen(tmp,'w','ieee-le');assert(fid>=0);guard=onCleanup(@()fclose(fid));
    assert(fwrite(fid,phase,'double')==numel(phase));clear guard
    [ok,msg]=movefile(tmp,[prefix '.bin'],'f');assert(ok,msg);
    tmp=tempname(folder);fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);guard=onCleanup(@()fclose(fid));
    fprintf(fid,'%s\n',jsonencode(result));clear guard
    [ok,msg]=movefile(tmp,[prefix '.json'],'f');assert(ok,msg);
    fprintf('Group %d complete, %d trajectories, %.1f s.\n',group,n,toc(started));
end
end

function arms=conditions(group,folder,p,follow)
% 每行依次为DAC位宽、ADC脚噪声µV、ADC抖动LSB RMS、ADC位宽、差分Vpp、双路相同增益、DAC INL幅值LSB。
arms=[];
if group>=10
    a=follow.settings_dac_adc_span_gain_inl;
    arms=[a(:,1) repmat([follow.noise_uV follow.dither],size(a,1),1) a(:,2:end)];
    % 附加同轨40 µV对照，仅用于区分种子/初角和噪声效应，不参与20 µV预设五臂验收。
    arms=[arms;16 40 0 16 2 1 0;12 40 0 16 2 1 0];
    return
end
if group<=3
    for u=p.noise_uV(:)'
        for d=p.dither_rms_lsb(:)'
            arms=[arms;16 u d 16 2 1 0;12 u d 16 2 1 0]; %#ok<AGROW>
        end
    end
    return
end
% 只读取前三组标定工况，逐档检查正噪声下最差记录。零噪声为独立诊断点。
u=0;d=0;training=cell(1,3);
for i=1:3
    file=fullfile(folder,sprintf('timing69_group%d.json',i));
    data=jsondecode(fileread(file));assert(data.group==i && isequal(data.seed(:),p.archived_seeds(i,:)'));
    training{i}=data.rows(:);
end
records=vertcat(training{:});
for dith=p.dither_rms_lsb(:)'
    for level=p.noise_uV(2:end)'
        select=[records.noise_uV]==level & [records.dither]==dith;
        assert(nnz(select)==36);
        if ~all([records(select).pass]),break;end
        if level>u,u=level;d=dith;end
    end
end
if u==0,u=20;end
fprintf('Frozen setting %g uV, %.1f LSB.\n',u,d);
if group<=6
    arms=[16 u d 16 2 1 0;12 u d 16 2 1 0];
else
    for bits=[16 12]
        arms=[arms;bits u d 14 1.6 1 0;bits u d 14 1 .8 0;bits u d 14 1 1 0;bits u d 16 1.2 1 0]; %#ok<AGROW>
    end
    arms=[arms;12 u d 16 2 1 .25;12 u d 16 2 1 1];
end
end

function [row,phase]=one_run(c,K,stream,point,a,s,cal,p)
% 双路物理增益相同，ADC之后做对应逆增益。以原C/V输出为参考面折算电压、轨和噪声。
bits=a(1);gain=a(6);c.p.dac_bits=bits;c.dacStep=2^-bits;
c.p.adc_bits=a(4);c.adcStep=a(5)/gain/2^a(4);c.adcMin=-a(5)/(2*gain);c.adcMax=-c.adcMin-c.adcStep;
c.p.adc_noise_rms=(a(2)/1e6)/gain;c.p.adc_dither_lsb_rms=a(3);
arm=struct('step',c.dacStep,'low_code',max(-2^(bits-1),ceil(c.dacMin/c.dacStep)), ...
    'high_code',min(2^(bits-1)-1,floor(c.dacMax/c.dacStep)), ...
    'shape',bits==12,'dither',false,'coefficient',2-2^-14-2^-20,'project',(2/c.n)*K.drive');
if a(7)==0
    quantizer=@(v,h)timing68_quantize(v,h,arm);
else
    quantizer=@(v,h)analog_dac(v,h,arm,a(7));
end
[f,st]=adc55_fast_run(c,K,stream,false,ones(p.frames,1),false,quantizer);
phase=f(:,4);valid=all(f(:,[5:8 10])==1,2);
q=st.drive_quantizer;clips=[st.adc_clip_ticks st.dac_clip_ticks q.clipped_samples];
assert(numel(phase)==p.frames && q.frames==p.frames && all(isfinite(phase)));
ok=all(valid) && ~any(clips);counts=[];avg=[];pass=false;
if ok
    dt=1/p.frame_Hz;angle=split_bias_angle(phase,f(:,9),dt,c.splitCalibration,p.split_Hz);
    [rates,ready]=timing59_rates(f(:,1),angle,valid,dt,s.windows_s(:)');
    [~,dir]=timing62_release(rates,ready,cal.D(:)',cal.Z);
    for first=[5101 1701]
        ix=first:p.frames;v=dir(ix,2);
        counts(end+1,:)=[nnz(v<0) nnz(v==0) nnz(v>0)]; %#ok<AGROW>
        avg(end+1,:)=mean(rates(ix,2:3),1); %#ok<AGROW>
    end
    v=dir(5101:end,2);
    if point(2)==0
        pass=1000*nnz(v)<15*numel(v);
    else
        pass=100*nnz(v==sign(point(2)))>88*numel(v) && ~any(v*point(2)<0);
    end
end
row=struct('beta',point(1),'truth',point(2),'dac',bits,'noise_uV',a(2),'dither',a(3), ...
    'adc',a(4),'span',a(5),'gain',gain,'inl',a(7),'clips',clips,'valid_frames',nnz(valid), ...
    'peak_pin_V',st.peak_V*gain,'margin_pin_V',st.min_margin_V*gain,'pass',pass, ...
    'counts',counts,'mean_rates',avg,'carrier_uV',1e6*sqrt(q.carrier_sum_sq_V2/(2*q.frames)));
end

function [u,h]=analog_dac(raw,h,arm,magnitude)
% 在量化器反馈环之外施加两轴相反极性的64码周期静态传递误差，模拟数字环看不到的DAC偏差。
[u,h]=timing68_quantize(raw,h,arm);
ideal=arm.project*(u-raw);
u=u+arm.step*magnitude*sin((2*pi/64)*(u/arm.step)).*[1 -1];
actual=arm.project*(u-raw);
h.carrier_sum_sq_V2=h.carrier_sum_sq_V2+sum(actual.^2-ideal.^2,'all');
end
