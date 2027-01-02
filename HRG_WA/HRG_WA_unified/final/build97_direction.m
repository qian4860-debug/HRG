function build97_direction()
% 构建独立原生联合帕累托优化方向状态机 WA97_Fixed_Direction.slx（严格冻结 zThr，含饱和与峰值遥测）。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA97_Fixed_Direction';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/1700,17),...
    'StopTime','18','EnableMultiTasking','off','ReturnWorkspaceOutputs','on',...
    'AlgebraicLoopMsg','error','SaveTime','off','SaveOutput','on',...
    'SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#97 联合帕累托优化 Q22 解耦 Page-CUSUM 方向状态机（严格冻结 zThr=0.0848516，含饱和与峰值遥测）');
g=plant83Graph(m);
fixed97_direction_graph(g);
names={'r80','r480','ready','angleValid','blank'};
for i=1:numel(names)
    set_param([m '/' names{i}],'SampleTime',num2str(1/1700,17),'Interpolate','off');
end
g.finish();
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
rehash;
fprintf('Built %s.slx\n',m);
end
