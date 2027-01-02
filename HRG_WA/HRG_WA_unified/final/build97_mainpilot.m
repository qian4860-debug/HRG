function build97_mainpilot()
% 构建独立原生偶次防互调双音 (6,12) + 单击大阶跃极点反演模块 WA97_Fixed_MainPilot.slx。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA97_Fixed_MainPilot';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/1700,17),...
    'StopTime','18','EnableMultiTasking','off','ReturnWorkspaceOutputs','on',...
    'AlgebraicLoopMsg','error','SaveTime','off','SaveOutput','on',...
    'SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#97 偶次防互调双音 (6,12) CORDIC + 二步牛顿 + 单击大阶跃自适应跟踪器（含饱和与峰值遥测）');
g=plant83Graph(m);
fixed97_mainpilot_graph(g,case93(200,50,1,0));
names={'IA1','QA1','IA2','QA2','IB1','QB1','IB2','QB2','T_hat','enabled'};
for i=1:numel(names)
    set_param([m '/' names{i}],'SampleTime',num2str(1/1700,17),'Interpolate','off');
end
g.finish();
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
rehash;
fprintf('Built %s.slx\n',m);
end
