function report=timing59_native(project,folder)
% 五电极原生动态闭环。仿真输入只切换机电系数，在线估计只接收实际发布的候选记录。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
model='hrg_causal_rate_native'; assert(~bdIsLoaded(model),'请先保存并关闭同名已打开模型。');
seed=[876127 1307059 2871271]; c=timing59_setup(project,39.375,[0 8],seed,1);
% 在临时目录从干净母版构建；成功编译和验证后才替换交付模型。
build=tempname;mkdir(build); tmpModel=wa82_parameters(model,build,struct('c',c));
load_system('simulink');load_system(tmpModel); closeModel=onCleanup(@()close_system(model,0)); %#ok<NASGU>
blocks=find_system(model,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(model,'SFBlockType','MATLAB Function')));
save_system(model); fprintf('原生模型已生成，开始 %.2f s 全程逐拍仿真。\n',c.duration);
out=wa82_sim(model); f=out.angleCandidates; score=out.causalScore;
assert(size(f,1)==4*c.plateauFrames && isequal(score(:,1),f(:,1)));
dt=c.Ts*c.frame; good=all(f(:,[7 8 10])==1,2);
angle=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
[check,ready]=timing59_rates(f(:,1),angle,good,dt);
nativeRate=score(:,[3 5]); nativeReady=logical(score(:,[4 6])); mask=ready & nativeReady;
angleError=max(abs(score(:,2)-angle)); rateError=max(abs(nativeRate(mask)-check(mask)));
assert(isequal(ready,nativeReady) && isequal(isnan(nativeRate),~ready) && angleError<1e-10 && rateError<1e-7);
% 独立记录物理选择器的慢时钟；闭环测量记录没有这个输入。终点额外一帧沿用零速。
level=out.physicalLevel; expected=[repelem(c.levelOrder,c.plateauFrames) c.levelOrder(end)]';
assert(isequal(level,expected)); idx=find(diff(level)~=0);edges=idx(:)'*dt;
assert(max(abs(edges-c.eventTime_s))<1e-12);
counts=out.clipTicks; assert(numel(counts)==2);
report=struct('model',model,'rep',1,'polarity',1,'beta_deg',39.375,'offset_16',[0 8],'seeds',seed, ...
    'time_s',f(:,1),'angle_rad',score(:,2),'valid',good,'rate_mrad_s',nativeRate,'ready',nativeReady, ...
    'angle_delta_rad',angleError,'rate_delta_mrad_s',rateError,'measured_switch_s',edges, ...
    'adc_clip_ticks',counts(1),'dac_clip_ticks',counts(2),'physical_ticks',round(c.duration/c.Ts)+1);
clear closeModel
copyfile(tmpModel,fullfile(folder,[model '.slx']));
fid=fopen(fullfile(folder,'timing59_native.json'),'w','n','UTF-8'); assert(fid>=0);
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));
fprintf('原生闭环完成：%d 帧，角度异差 %.3g rad，窗口异差 %.3g mrad/s。\n',size(f,1),angleError,rateError);
end
