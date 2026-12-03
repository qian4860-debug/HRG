function timing67_replay(project,folder)
% 第67号：在已知误报段之前一个480 ms窗口，交叉回放两种既有闭环的幅度/正交命令。
% 行号统一为实际施加命令的帧；来源检测发生在其上一帧。四种回放沿用16位DAC、ADC和同一组噪声。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
research=fullfile(project,'research');prior=fullfile(research,'dac_drive_trace_20261202');
addpath(fullfile(research,'zero_angle_attribution_20261201'),'-end');
s=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));
main66=jsondecode(fileread(fullfile(prior,'timing66_trace.json')));
extra66=jsondecode(fileread(fullfile(prior,'timing66_seed_repeat.json')));
% 读取冻结的回放窗口和种子。固定16位起始轨道及14位参照来自第66号归档。
protocol=jsondecode(fileread(fullfile(fileparts(mfilename('fullpath')),'timing67_protocol.json')));
angles=[protocol.cases.beta_deg];seeds=reshape([protocol.cases.seeds],3,[])';
episodes=reshape([protocol.cases.event_frame0],2,[])';truths=protocol.truth_mrad_s(:)';
sources=[16 16;14 16;16 14;14 14];
assert(round(.48*s.frame_rate_Hz)==protocol.lookback_frames && s.frames==6800);
assert(s.frame_rate_Hz==protocol.frame_rate_Hz && protocol.physical_split_Hz==.05 && protocol.adc_bits==16 && protocol.replay_dac_bits==16);
report=struct('revision',67,'source_bits_amplitude_quadrature',sources,'dac_bits',16,'adc_bits',16, ...
    'threshold_V',1e-12,'threshold_az4_rad',1e-12,'windows_s',s.windows_s,'D',cal.D,'Z',cal.Z, ...
    'frame_rate_Hz',s.frame_rate_Hz,'split_Hz',.05,'cases',[]);
records={};
for experiment=1:2
    beta=angles(experiment);episode=episodes(experiment,1);stop=episodes(experiment,2);
    start=episode-protocol.lookback_frames;s.frames=stop;seed=seeds(experiment,:);
    for truth=truths
        [a,K]=timing65_setup(project,s,beta,.05,truth,seed);b=a;b.p.dac_bits=16;b.dacStep=a.dacStep/4;
        if ~exist('stream','var'),stream=adc55_stream(a);end
        [h14,f14,src14]=history(a,K,stream);
        [h16,f16,src16,u16]=history(b,K,stream);
        archived=archive_phase(prior,main66,extra66,experiment,beta,truth);
        oldError=max(abs([f14(:,4) f16(:,4)]-archived(1:stop,:)),[],1);
        assert(all(oldError<1e-13),'原始闭环与66号同初角、同种子历史相位不一致。');
        % 重放公共前缀到切换边缘。历史保存的实际16位DAC码已经逐样本与未拆分命令对过。
        x=b.x0;
        for j=1:start
            ix=(j-1)*b.n+(1:b.n);u=u16(ix,:)*b.dacStep;
            state=K.base*x+K.input*reshape(u',[],1);x=K.advance*state;
        end
        f0=(0:stop-1)';data=[f0 f16(:,1) h14 h16];
        names=[{'frame0','t_s'} command_names(14) command_names(16)];
        caseArms={};baseVolts=u16*b.dacStep;
        for p=1:size(sources,1)
            bits=sources(p,:);tag=sprintf('a%dq%d',bits(1),bits(2));
            % 两个支路来自同一次闭环时直接复用该闭环原始加法次序，避免半LSB附近的浮点伪差。
            if isequal(bits,[16 16])
                command=h16(:,9:12);
            elseif isequal(bits,[14 14])
                command=h14(:,9:12);
            elseif bits(1)==14
                command=h14(:,1:4)+h16(:,5:8);
            else
                command=h16(:,1:4)+h14(:,5:8);
            end
            [phase,drive,valid,clips]=replay(b,K,stream,start,x,command,h16(:,9:12),baseVolts,f16(:,2:4));
            assert(all(valid) && ~any(clips));
            if p==1
                assert(max(abs(phase-f16(:,2:4)),[],'all')<1e-13 && ~any(drive(:,2)),'原轨道对照失败。');
                mechReference=phase;
            end
            % 未干预前保留原来已建立的角度起点和因果窗口，不能在截取的事件左端清空积分器。
            delta=diff(phase(:,3));body=[0;cumsum(-atan2(sin(delta),cos(delta))/(4*b.B))];
            angle=split_bias_angle(phase(:,3),body,1/s.frame_rate_Hz,b.splitCalibration,.05);
            [rate,ready]=timing59_rates(f16(:,1),angle,valid,1/s.frame_rate_Hz,s.windows_s(:)');
            [~,dirs]=timing62_release(rate,ready,cal.D(:)',cal.Z);dir=dirs(:,2);
            use=episode+1:stop;assert(all(ready(start+1:stop,:),'all'));
            [events,peaks]=differences(phase,mechReference,drive,b,start);
            caseArms{p}=struct('tag',tag,'events',events,'peak_az4_rad',peaks, ...
                'episode_mean_rate_mrad_s',mean(rate(use,:),1),'episode_counts_neg_wait_pos', ...
                [sum(dir(use)<0),sum(dir(use)==0),sum(dir(use)>0)],'clips',clips,'valid_count',sum(valid)); %#ok<AGROW>
            data=[data phase angle rate dir drive]; %#ok<AGROW>
            names=[names strcat([tag '_'],{'mech','cv','digital','angle','r80','r240','r480','d480', ...
                'cmd_delta_V','drive_delta_V','first_slot0'})]; %#ok<AGROW>
        end
        csv=sprintf('timing67_case%02d.csv',numel(records)+1);write_csv(folder,csv,names,data);
        records{end+1}=struct('beta_deg',beta,'truth_mrad_s',truth,'seeds',seed,'start_frame0',start, ...
            'episode_frame0',episode,'stop_frame0',stop,'csv',[csv '.gz'],'archive_phase_delta_rad',oldError, ...
            'history_stats',[src14 src16],'arms',[caseArms{:}]); %#ok<AGROW>
        fprintf('Case %d: beta %.6f, truth %+.2g, counts %s\n',numel(records),beta,truth, ...
            mat2str(vertcat(records{end}.arms.episode_counts_neg_wait_pos)));
        clear u16 baseVolts
    end
    clear stream
end
report.cases=[records{:}];report.B=b.B;report.split_calibration=b.splitCalibration;report.clock_Hz=1/b.Ts;
report.frame_ticks=b.frame;report.drive_ticks=b.n;report.publish_tick_in_frame0=b.validEnd+b.adcLatency;
report.dac_step_V=b.dacStep;report.adc_step_V=b.adcStep;report.rails_V=[b.adcMin b.adcMax b.dacMin b.dacMax];
file=[tempname(folder) '.json'];fid=fopen(file,'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(report));clear guard
[ok,msg]=movefile(file,fullfile(folder,'timing67_replay.json'),'f');assert(ok,msg);
end

function [h,f,stats,stored]=history(c,K,stream)
% 只读共享闭环实际 ADC/DAC 码；由 ADC 码恢复原控制器输入，不用机械真值替代反馈。
[f,st,codes]=adc55_fast_run(c,K,stream,true);
assert(all(f(:,[5:8 10])==1,'all') && ~st.adc_clip_ticks && ~st.dac_clip_ticks && all(c.startCommand==0));
nf=size(f,1);h=zeros(nf,12);mismatch=0;peak=0;
for j=1:nf
    ix=(j-1)*c.n+(1:c.n);
    raw=K.drive*reshape(h(j,9:12),2,2)';
    rec=min(c.dacMax,max(c.dacMin,round(raw/c.dacStep)*c.dacStep));
    mismatch=mismatch+nnz(rec~=codes.dac(ix,:)*c.dacStep);
    peak=max(peak,max(abs(h(j,1:4)+h(j,5:8)-h(j,9:12))));
    if j==nf,break;end
    adc=codes.adc(ix,:)*c.adcStep;
    iq=K.adcDetect*(2/c.n)*reshape(adc'*K.sense,[],1);
    I=iq(1:2);Q=iq(3:4);energy=dot(I,I)+dot(Q,Q);
    phi=atan2(2*dot(I,Q),dot(I,I)-dot(Q,Q))/2;R=[cos(phi) -sin(phi);sin(phi) cos(phi)];
    principal=[I Q]*R;e=principal(:,1)/max(norm(principal(:,1)),1e-9);
    fs=-(c.gamma+c.agc*(1-sqrt(energy)))*e;fc=-c.quad*principal(:,2);
    amp=c.forceScale*[zeros(2,1) fs]*R';quad=c.forceScale*[fc zeros(2,1)]*R';whole=c.forceScale*[fc fs]*R';
    h(j+1,:)=[(c.drive*amp(:))' (c.drive*quad(:))' (c.drive*whole(:))'];
end
assert(mismatch==0 && peak<1e-12);
stats=struct('bits',c.p.dac_bits,'count_code_mismatch',mismatch,'sum_command_absmax_V',peak, ...
    'agc',c.agc,'gamma',c.gamma,'quad',c.quad,'force_scale',c.forceScale);
if nargout>3,stored=codes.dac;end
end

function [phase,drive,valid,clips]=replay(c,K,stream,start,x,cmd,ref,baseVolts,phase)
% 公共前缀状态已推进到 start。切换后固定命令历史，保留同一外加转速及两路模拟噪声全过程。
nf=size(phase,1);drive=zeros(nf,3);drive(:,3)=-1;valid=true(nf,1);clips=[0 0];
connected=c.senseStart+(0:c.validEnd-c.senseStart-1);v=c.validStart-c.senseStart+1:c.validEnd-c.senseStart;
dither=c.p.adc_dither_lsb_rms*c.adcStep;
for j=start+1:nf
    base=(j-1)*c.frame;ix=(j-1)*c.n+(1:c.n);
    raw=K.drive*reshape(cmd(j,:),2,2)';rawRef=K.drive*reshape(ref(j,:),2,2)';
    volts=min(c.dacMax,max(c.dacMin,round(raw/c.dacStep)*c.dacStep));diffV=volts-baseVolts(ix,:);
    drive(j,1:2)=[max(abs(raw-rawRef),[],'all'),max(abs(diffV),[],'all')];
    slot=find(any(diffV~=0,2),1);if ~isempty(slot),drive(j,3)=slot-1;end
    state=K.base*x+K.input*reshape(volts',[],1);
    clean=reshape(K.cv*state,2,[])';analog=clean+c.p.adc_noise_rms*stream(base+connected+1,1:2);
    analog=analog+dither*stream(base+connected+1,3:4);analog=analog(v,:);
    adc=min(c.adcMax,max(c.adcMin,round(analog/c.adcStep)*c.adcStep));
    clips=clips+[nnz(any(analog<c.adcMin | analog>c.adcMax,2)),nnz(any(raw<c.dacMin | raw>c.dacMax,2))];
    cleanIQ=c.detect*(2/c.n)*reshape(clean(v,:)'*K.sense,[],1);
    digital=K.adcDetect*(2/c.n)*reshape(adc'*K.sense,[],1);
    nodes=[K.motion*state,cleanIQ,digital];
    % 三节点分别使用同一 Stokes 角和能量/线性判据，先判有效后计算导航输出。
    for k=1:3
        i=nodes(1:2,k);q=nodes(3:4,k);p=i.^2+q.^2;
        ss=p(1)-p(2);m=2*(i(1)*i(2)+q(1)*q(2));energy=dot(i,i)+dot(q,q);
        phase(j,k)=atan2(m,ss);valid(j)=valid(j) && energy>=c.minEnergy && hypot(ss,m)>=c.minLinearity*energy;
    end
    x=K.advance*state;
end
end

function [e,peaks]=differences(phase,ref,drive,c,start)
% 所有事件相对同一16+16轨道。-1表示限定阶段未发生，时钟与帧一律从0计。
d=atan2(sin(phase-ref),cos(phase-ref));peaks=max(abs(d(start+1:end,:)),[],1);
ix=find(drive(:,1)>1e-12,1);e.command_frame0=-1;if ~isempty(ix),e.command_frame0=ix-1;end
ix=find(drive(:,3)>=0,1);e.drive_tick0=-1;if ~isempty(ix),e.drive_tick0=(ix-1)*c.frame+drive(ix,3);end
e.phase_frames0=-ones(1,3);
for k=1:3
    j=find(abs(d(:,k))>1e-12,1);if ~isempty(j),e.phase_frames0(k)=j-1;end
end
end

function n=command_names(bits)
% 命令按 X余弦、Y余弦、X正弦、Y正弦排列；总量为原闭环原加法次序所得。
n={};for role={'a','q','total'}
    n=[n strcat(sprintf('src%d_%s_',bits,role{1}),{'xc','yc','xs','ys'})]; %#ok<AGROW>
end
end

function p=archive_phase(prior,main,extra,whichPair,beta,truth)
% 两处事件分别来自第66号原种子与第二组新增种子；逐帧核对两个源闭环。
if whichPair==1
    row=main.pairs([main.pairs.beta_deg]==beta & [main.pairs.speed_mrad_s]==truth);assert(isscalar(row));
    tmp=tempname;mkdir(tmp);guard=onCleanup(@()rmdir(tmp,'s')); %#ok<NASGU>
    f=gunzip(fullfile(prior,row.csv),tmp);opts=detectImportOptions(f{1});opts.SelectedVariableNames={'b14_digital_az4_rad','b16_digital_az4_rad'};
    tbl=readtable(f{1},opts);p=[tbl.b14_digital_az4_rad tbl.b16_digital_az4_rad];
else
    row=extra.rows([extra.rows.rep]==2 & [extra.rows.beta_deg]==beta & [extra.rows.truth_mrad_s]==truth);
    assert(numel(row)==2);p=[row([row.bits]==14).phase_rad row([row.bits]==16).phase_rad];
end
end

function write_csv(folder,name,names,data)
% 双精度往返文本压缩保存，先写临时文件再替换单个成品。
assert(size(data,2)==numel(names));tmp=[tempname(folder) '.csv'];fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',strjoin(names,','));
fmt=[repmat('%.17g,',1,numel(names)-1),'%.17g\n'];fprintf(fid,fmt,data');clear guard
gz=gzip(tmp);[ok,msg]=movefile(gz{1},fullfile(folder,[name '.gz']),'f');assert(ok,msg);delete(tmp);
end
