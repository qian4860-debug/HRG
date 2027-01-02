function build99_slopes_epoch()
% 构建第 99 号高裕度 48 位零漂移整数 OLS (int32 Q20 ±2048 mrad/s) 与 Q25 纪元模块 WA99_Fixed_SlopesEpoch.slx。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA99_Fixed_SlopesEpoch';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard=onCleanup(@()close_system(m,0));
ts=num2str(1/1700,17);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',ts,'StopTime','6',...
    'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
    'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#99 高裕度零浮点漂移 48 位整数递推 OLS 斜率 (int32 Q20 ±2048 mrad/s, >=2.37 bit 裕度) 与 Q25 纪元模块');
ws=get_param(m,'ModelWorkspace');
assignin(ws,'zThr',0.08485160462989885);
assignin(ws,'dThr',0.0068);
assignin(ws,'epochWait',136);
assignin(ws,'rateLimit',0.01);
g=plant83Graph(m);
fixed99_slopes_epoch_graph(g,1/1700);
ins=find_system(m,'SearchDepth',1,'BlockType','Inport');
for k=1:numel(ins)
    set_param(ins{k},'SampleTime',ts,'Interpolate','off');
end
g.finish();
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
rehash;
fprintf('Built %s.slx\n',m);
end
