function build98_slopes_epoch()
% 构建独立原生 48 位零漂移整数 OLS 斜率与纪元模块 WA98_Fixed_SlopesEpoch.slx。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA98_Fixed_SlopesEpoch';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard=onCleanup(@()close_system(m,0));
ts=num2str(1/1700,17);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',ts,'StopTime','6',...
    'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
    'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#98 零浮点漂移 48 位整数递推 OLS 斜率 (r80/r480) 与 Q23 纪元/有界角模块');
ws=get_param(m,'ModelWorkspace');
assignin(ws,'zThr',0.08485160462989885);
assignin(ws,'dThr',0.0068);
assignin(ws,'epochWait',136);
assignin(ws,'rateLimit',0.01);
g=plant83Graph(m);
fixed98_slopes_epoch_graph(g,1/1700);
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
