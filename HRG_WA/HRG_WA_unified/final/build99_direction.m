function build99_direction()
% 构建第 99 号冷启拉入排空门 + 瞬时一致性帕累托方向状态机 WA99_Fixed_Direction.slx。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA99_Fixed_Direction';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/1700,17),...
    'StopTime','18','EnableMultiTasking','off','ReturnWorkspaceOutputs','on',...
    'AlgebraicLoopMsg','error','SaveTime','off','SaveOutput','on',...
    'SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#99 冷启拉入排空门 (816帧) + 瞬时一致性 (4.0 urad/s) 帕累托 Q22 Page-CUSUM 方向状态机（严格冻结 zThr=0.0848516）');
g=plant83Graph(m);
fixed99_direction_graph(g);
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
