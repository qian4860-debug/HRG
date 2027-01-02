function build98_direction()
% 构建独立原生严格帕累托支配方向状态机 WA98_Fixed_Direction.slx（C2: 255 帧 7/3, k=0.0056, h=0.42）。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA98_Fixed_Direction';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/1700,17),...
    'StopTime','18','EnableMultiTasking','off','ReturnWorkspaceOutputs','on',...
    'AlgebraicLoopMsg','error','SaveTime','off','SaveOutput','on',...
    'SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#98 严格帕累托支配 Q22 解耦 Page-CUSUM 方向状态机（严格冻结 zThr=0.0848516，C2 参数）');
g=plant83Graph(m);
fixed98_direction_graph(g);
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
