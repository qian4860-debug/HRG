function build98_bound_guard()
% 构建独立原生 Q16 mHz 定点三源动态共模可信上界模块 WA98_Fixed_BoundGuard.slx。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA98_Fixed_BoundGuard';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard=onCleanup(@()close_system(m,0));
ts=num2str(1/1700,17);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',ts,'StopTime','12',...
    'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
    'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#98 Q16 mHz 定点三源动态共模可信上界（支持 900/15000 mHz 可配限值与饱和/峰值遥测）');
ws=get_param(m,'ModelWorkspace');
assignin(ws,'boundRange98',15000);
g=plant83Graph(m);
fixed98_bound_guard_graph(g,1/1700,'boundRange98');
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
