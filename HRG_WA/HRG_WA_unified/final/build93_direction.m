function build93_direction()
% 原生方向估计器，五路标量输入。测试与整机共享同一建图函数。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA93_Direction';assert(~bdIsLoaded(m));load_system('simulink');
new_system(m);guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/1700,17),...
    'StopTime','18','EnableMultiTasking','off','ReturnWorkspaceOutputs','on',...
    'AlgebraicLoopMsg','error','SaveTime','off','SaveOutput','on','SaveFormat','Dataset',...
    'OutputSaveName','yout','Description','低速方向启停与反转判别，断测立即停发并等待完整角窗');
g=plant83Graph(m);direction93_graph(g);
for i=1:5
    names={'r80','r480','ready','angleValid','blank'};
    set_param([m '/' names{i}],'SampleTime',num2str(1/1700,17),'Interpolate','off');
end
g.finish();set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
end
