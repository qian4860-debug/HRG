function report=verify_converter_native(project,folder)
% 原生闭环量化验证。短轨逐拍检查 ADC/DAC 码、发布标志和噪声注入节点；
% 长轨在两个低速方向联合检查 160–240 ms 成对增益，原始门限来自第49号。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
addpath(fullfile(project,'research','three_angle_observation_20261115'), ...
    fullfile(project,'research','adc_robustness_20261123'));
cal=jsondecode(fileread(fullfile(project,'research','three_angle_observation_20261115','split_bias_verification.json')));
W=cal.modes(strcmp({cal.modes.mode},'tdm_shared')).calibration_rad_s;
model='hrg_adc_robustness_native';
c=adc55_config(12,28.125,.3,'both',1,project,.24); c.logDecimation=64;
h68_build(folder,{model},{c},false,true,true);
load_system(fullfile(folder,[model '.slx'])); closer=onCleanup(@() close_system(model,0)); %#ok<NASGU>
sub=[model '/Converters'];
% 左到右四个通道组均为 X/Y 向量，便于分辨 LSB 电压抖动与采样时刻的变化。
node={'ADC input','ADC noise RMS','ADC dither voltage','ADC input with dither'};
add_block('simulink/Sinks/Scope',[sub '/ADC perturbations'],'NumInputPorts','4','Position',[1650 90 1720 190]);
for k=1:numel(node),add_line(sub,[node{k} '/1'],sprintf('ADC perturbations/%d',k),'autorouting','on');end
set_param([sub '/ADC perturbations'],'Description','依次为干净 C/V、ADC 端电压噪声、非减法均匀抖动、最终量化前电压，单位 V。');
set_param(model,'Description','配阻分时复用，第55号原生闭环。默认 12 位、共同增益 10、噪声与电压抖动并用。');
save_system(model);
blocks=find_system(model,'FollowLinks','on','LookUnderMasks','all','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(model,'SFBlockType','MATLAB Function')));
rows={};pairs={}; windows=[.02 .06;.16 .24];
for bits=[12 16]
    for arm=["clean","noise","dither","both"]
        c=adc55_config(bits,28.125,.3,char(arm),1,project,.006);c.logDecimation=1;
        rows{end+1}=runCase(model,c,arm,.3,W,windows); %#ok<AGROW>
    end
    for rate=[-.3 .3]
        c=adc55_config(bits,28.125,rate,'both',1,project,.24); c.logDecimation=64;
        rows{end+1}=runCase(model,c,"both",rate,W,windows); %#ok<AGROW>
    end
    pos=rows{end}.native_rates_mrad_s;neg=rows{end-1}.native_rates_mrad_s;
    g=(pos-neg)/.6;
    pairs{end+1}=struct('bits',bits,'amplitude_mrad_s',.3,'native_gain',g, ...
        'directions_ok',pos>0 & neg<0,'pair_pass',abs(g-1)<=.05 & pos>0 & neg<0 & abs(pos-.3)<=.25 & abs(neg+.3)<=.25); %#ok<AGROW>
end
report=struct('scope','native fixed-step PEC gyro; 6 ms sample checks, 240 ms frame and paired gain checks', ...
    'score_windows_s',windows,'runs',[rows{:}],'pairs',[pairs{:}]);
fid=fopen(fullfile(folder,'native_converter_verification.json'),'w','n','UTF-8');assert(fid>=0);
cl=onCleanup(@() fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
% 对拍门限独立于器件性能。某工况的速率未达标，两个实现仍应给出相同判定。
for r=report.runs
    assert(r.events_match && r.adc_dac_code_mismatches==0 && ...
        max(r.max_azimuth_delta_rad,r.body_max_delta_rad)<1e-7,'原生与 MATLAB 的帧、码或角度不一致。');
    if r.seconds>=.24
        assert(all(abs(r.native_rates_mrad_s-r.matlab_rates_mrad_s)<1e-7),'长轨速率未对齐。');
    end
end
end

function row=runCase(model,c,arm,rate,W,windows)
% 短轨遍历全部码值；长轨仅抽取每64拍的转换器信号，同时检查所有发布帧。
[~,mat,~,~,ref]=five_reference(c,false);
in=Simulink.SimulationInput(model); in=in.setVariable('c',c,'Workspace',model);
in=in.setModelParameter('SaveTime','off'); output=sim(in); native=output.angleCandidates;
trace=output.trace;assert(isequal(size(mat),size(trace)) && isequal(size(ref),size(native)));
codeDiff=nnz(mat(:,5:8)~=trace(:,5:8));
eventsMatch=isequal(mat(:,[1:4 9 15 20:22]),trace(:,[1:4 9 15 20:22])) && isequal(ref(:,[5:8 10]),native(:,[5:8 10]));
diff=ref(:,2:4)-native(:,2:4); maxAz=max(abs(atan2(sin(diff),cos(diff))),[],'all');
nr=nan(1,2); mr=nr;
if c.duration>=.24 && all(native(:,5:8)==1,'all') && all(ref(:,5:8)==1,'all')
    nr=score(native,c,W,windows); mr=score(ref,c,W,windows);
end
row=struct('bits',c.p.adc_bits,'arm',arm,'truth_mrad_s',rate,'seconds',c.duration, ...
    'trace_decimation',c.logDecimation,'compared_trace_rows',size(trace,1),'compared_frames',size(native,1), ...
    'adc_dac_code_mismatches',codeDiff,'events_match',eventsMatch,'max_azimuth_delta_rad',maxAz, ...
    'body_max_delta_rad',max(abs(ref(:,9)-native(:,9))),'native_rates_mrad_s',nr,'matlab_rates_mrad_s',mr);
fprintf('%d bit %s %+.1f mrad/s %.3f s: codes %d, angle delta %.3g\n',c.p.adc_bits,arm,rate,c.duration,codeDiff,maxAz);
end

function rate=score(obs,c,W,windows)
% 与第54号相同的浮点半开窗和冻结频差读数；斜率单位换算为 mrad/s。
t=obs(:,1)-obs(1,1); a=split_bias_angle(obs(:,4),obs(:,9),c.frame*c.Ts,W,.05);
rate=zeros(1,2);
for j=1:2
    used=t>=windows(j,1) & t<windows(j,2); x=t(used)-mean(t(used));
    rate(j)=1000*(x'*a(used))/(x'*x);
end
end
