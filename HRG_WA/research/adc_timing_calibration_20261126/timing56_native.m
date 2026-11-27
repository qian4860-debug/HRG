function report=timing56_native(project,folder)
% 五电极分时复用原生模型。分别实现物理采样时差、数字 I/Q 校正和参考质量门。
% 短程比较所有 ADC/DAC 码；长程比较每64拍的码及每一帧的候选角和发布状态。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
addpath(fullfile(project,'research','three_angle_observation_20261115'), ...
    fullfile(project,'research','adc_robustness_20261123'));
model='hrg_timing_calibration_native'; bits=16; beta=28.125; offset=[0 8];
[c,~]=makeConfig(project,bits,beta,0,offset,.24,"corrected");
h68_build(folder,{model},{c},false,true,true);
load_system(fullfile(folder,[model '.slx'])); closeModel=onCleanup(@()close_system(model,0)); %#ok<NASGU>
buildBlocks(model); save_system(model);
allBlocks=find_system(model,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(allBlocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(model,'SFBlockType','MATLAB Function')));
baseline=jsondecode(fileread(fullfile(project,'research','three_angle_observation_20261115','split_bias_verification.json')));
cal=baseline.modes(strcmp({baseline.modes.mode},'tdm_shared')).calibration_rad_s;
rows={};
for arm=["uncorrected","corrected","unlocked"]
    [c,q]=makeConfig(project,bits,beta,.3,offset,.006,arm);
    rows{end+1}=compareRun(model,c,q,.3,offset,arm,cal); %#ok<AGROW>
end
% 负偏移的首个连接拍钳位；有效积分窗晚于接通拍，仍按原细步孔径取样。
[c,q]=makeConfig(project,12,61.875,-.3,[-1 0],.006,"corrected");
rows{end+1}=compareRun(model,c,q,-.3,[-1 0],"corrected",cal);
for rate=[-.3 0 .3]
    [c,q]=makeConfig(project,bits,beta,rate,offset,.24,"corrected");
    rows{end+1}=compareRun(model,c,q,rate,offset,"corrected",cal); %#ok<AGROW>
end
neg=rows{end-2}.rate_mrad_s; zero=rows{end-1}.rate_mrad_s; pos=rows{end}.rate_mrad_s;
gain=(pos-neg)/.6; signs=neg<0 & pos>0; abserr=abs(neg+.3)<=.25 & abs(pos-.3)<=.25;
pair=struct('gain',gain,'directions_pass',signs,'both_absolute_pass',abserr,...
    'pair_pass',abs(gain-1)<=.05 & signs & abserr,'zero_pass',abs(zero)<=.25);
report=struct('runs',[rows{:}],'pair_16b_corrected',pair,'windows_s',[.02 .06;.16 .24]);
fid=fopen(fullfile(folder,'timing56_native.json'),'w','n','UTF-8'); assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end

function [c,q]=makeConfig(project,bits,beta,v,offset,duration,arm)
% 独立参考只看电压原码和参考元数据；无锁时保留原始 I/Q 作诊断并封锁发布。
[c,nominal]=timing56_config(project,bits,beta,v,offset);
c.duration=duration; c.logDecimation=1+63*(duration>=.24);
c.firstSamplePickoff=c.pickoff; c.firstSamplePickoff(offset<0,:)=nominal(offset<0,:);
cap=timing56_reference_capture(bits,c.Ts*offset/16,560071);
if arm=="unlocked", cap.reference_locked=false; end
q=timing56_estimate(cap); c.refOK=q.ok; c.timingIQ=eye(4);
if arm=="corrected",assert(q.ok); c.timingIQ=timing56_rotation(c.w,q.delay_s);end
if arm=="unlocked",assert(~q.ok);end
end

function buildBlocks(model)
% 模拟孔径投影读取包含 THX C/V 与抗混叠滤波器的物理状态；保留名义组端读数探针。
p=[model '/Four electrode groups and COM'];
delete_line(p,'Group readout to X and Y/1','AFE/1');
add_block('simulink/Sinks/Terminator',[p '/Nominal CV monitor']);
add_line(p,'Group readout to X and Y/1','Nominal CV monitor/1','autorouting','on');
for item={"Effective aperture","First connected aperture"}
    name=char(item{1}); expr='c.pickoff';
    if strcmp(name,'First connected aperture'),expr='c.firstSamplePickoff';end
    add_block('simulink/Math Operations/Gain',[p '/' name],'Gain',expr,'Multiplication','Matrix(K*u)');
    add_line(p,'State vector/1',[name '/1'],'autorouting','on');
end
add_block('simulink/Discrete/Unit Delay',[p '/Previous contact'],'InitialCondition','false','SampleTime','c.Ts');
add_block('simulink/Signal Routing/Switch',[p '/First contact rule'],'Criteria','u2 ~= 0');
add_line(p,'Sense/1','Previous contact/1','autorouting','on');
add_line(p,'Effective aperture/1','First contact rule/1','autorouting','on');
add_line(p,'Previous contact/1','First contact rule/2','autorouting','on');
add_line(p,'First connected aperture/1','First contact rule/3','autorouting','on');
add_line(p,'First contact rule/1','AFE/1','autorouting','on');
set_param([p '/First contact rule'],'Description','接通后的第一拍将提前取样的通道钳在接通瞬间；有效窗内逐路使用冻结的物理偏移。');
% 在 ADC 量化支路上先按两路参考延迟旋转，再由名义系数进行通道解耦与缩放。
d=[model '/Coherent demodulation'];
delete_line(d,'Include current sample/1','IQ and channel calibration/1');
add_block('simulink/Math Operations/Gain',[d '/Frozen channel phase correction'],...
    'Gain','c.timingIQ','Multiplication','Matrix(K*u)','Description',...
    'I_X、I_Y、Q_X、Q_Y 分别按两路独立参考相位旋转。机械与未量化C/V观测沿用原解调。');
add_line(d,'Include current sample/1','Frozen channel phase correction/1','autorouting','on');
add_line(d,'Frozen channel phase correction/1','IQ and channel calibration/1','autorouting','on');
delete_line(d,'Valid fit/1','Frame usable/1');
add_block('simulink/Sources/Constant',[d '/Frozen reference valid'],'Value','c.refOK','OutDataTypeStr','boolean');
add_block('simulink/Logic and Bit Operations/Logical Operator',[d '/Fit and reference valid'],...
    'Operator','AND','Inputs','2','Description','只有解调拟合与独立校准参考均有效才允许进入导航及反馈。');
add_line(d,'Valid fit/1','Fit and reference valid/1','autorouting','on');
add_line(d,'Frozen reference valid/1','Fit and reference valid/2','autorouting','on');
add_line(d,'Fit and reference valid/1','Frame usable/1','autorouting','on');
add_block('simulink/Sinks/Scope',[d '/Timing calibration diagnostics'],'NumInputPorts','3','Description',...
    '依次显示未校正积分I/Q、校正后积分I/Q、发布质量门状态。');
add_line(d,'Include current sample/1','Timing calibration diagnostics/1','autorouting','on');
add_line(d,'Frozen channel phase correction/1','Timing calibration diagnostics/2','autorouting','on');
add_line(d,'Fit and reference valid/1','Timing calibration diagnostics/3','autorouting','on');
Simulink.BlockDiagram.arrangeSystem(d); Simulink.BlockDiagram.arrangeSystem(p);
set_param(model,'Description','五电极分时复用，第56号。默认Y延后半拍，16位、8倍增益，运行独立参考冻结后校正。');
end

function r=compareRun(model,c,q,v,offset,arm,cal)
% 逐拍 MATLAB 预乘数字矩阵作独立闭环；未量化 C/V 另用原增益从物理采样重算。
in=Simulink.SimulationInput(model); in=in.setVariable('c',c,'Workspace',model);
out=sim(in); trace=out.trace; native=out.angleCandidates;
bad=arm=="unlocked"; step=NaN; event=false; angles=nan(1,3); body=NaN; rates=[NaN NaN];
deltaRate=NaN; count=size(native,1); passed=nnz(native(:,8)); nADC=size(trace,1)*2;
if bad
    assert(count>0 && ~q.ok && passed==0 && all(native(:,7:8)==0,'all') && all(native(:,10)==0));
    assert(any(native(:,5) & native(:,6)) && ~any(trace(:,9)),'参考无锁时应有机械/干净C/V候选但不发布。');
else
    refc=c; refc.detect=c.detect*c.timingIQ;
    [~,ref,~,mon,obs]=five_reference(refc,true);
    assert(isequal(size(obs),size(native)) && isequal(size(ref),size(trace)));
    valid=mon(:,2)==1; clean=mon(valid,3:4); ticks=mon(valid,1);
    ns=c.n*count; cosphi=cos(c.w*(mod(ticks(1:ns),c.n)*c.Ts)); sinphi=sin(c.w*(mod(ticks(1:ns),c.n)*c.Ts));
    prodIQ=[clean(1:ns,:).*cosphi,clean(1:ns,:).*sinphi];
    fit=c.detect*(2/c.n)*reshape(sum(reshape(prodIQ,c.n,count,4),1),count,4)';
    i=fit(1:2,:); z=fit(3:4,:); st=(i.^2+z.^2);
    obs(:,3)=atan2(2*(i(1,:).*i(2,:)+z(1,:).*z(2,:)),st(1,:)-st(2,:))';
    step=nnz(trace(:,5:8)~=ref(:,5:8));
    event=isequal(trace(:,[1:4 9 15 20:22]),ref(:,[1:4 9 15 20:22])) && isequal(native(:,[5:8 10]),obs(:,[5:8 10]));
    err=obs(:,2:4)-native(:,2:4); angles=max(abs(atan2(sin(err),cos(err))),[],1);
    body=max(abs(obs(:,9)-native(:,9)));
    assert(event && step==0 && max([angles body])<1e-7 && max(abs(obs(:,1)-native(:,1)))<1e-12);
    if c.duration>=.24
        assert(all(native(:,5:8)==1,'all')); rates=score(c,native,cal);
        deltaRate=max(abs(rates-score(c,obs,cal))); assert(deltaRate<1e-7);
    end
end
r=struct('arm',arm,'bits',c.p.adc_bits,'offset_sixteenths',offset,'input_mrad_s',v,...
    'ref_ok',q.ok,'reference_reason',q.reason,'estimated_delay_s',q.delay_s,'seconds',c.duration,...
    'trace_decimation',c.logDecimation,'candidate_frames',count,'published_frames',passed,...
    'adc_scalar_trace_slots',nADC,'dac_scalar_trace_slots',nADC,'code_mismatch',step,...
    'events_compared',~bad,'events_match',event,'angle_delta_rad',angles,'body_delta_rad',body,...
    'rate_mrad_s',rates,'rate_delta_mrad_s',deltaRate);
fprintf('%s %+g, %.3fs: frames %d/%d, code diff %g, late rate %.6g\n',arm,v,c.duration,passed,count,step,rates(2));
end

function rate=score(c,obs,cal)
% 在冻结的20–60、160–240ms半开窗中估计补偿后角速率，单位 mrad/s。
t=obs(:,1)-obs(1,1); angle=split_bias_angle(obs(:,4),obs(:,9),c.frame*c.Ts,cal,.05);
w=[.02 .06;.16 .24];rate=zeros(1,2);
for k=1:2
    use=t>=w(k,1) & t<w(k,2); x=t(use)-mean(t(use));rate(k)=1000*(x'*angle(use))/(x'*x);
end
end
