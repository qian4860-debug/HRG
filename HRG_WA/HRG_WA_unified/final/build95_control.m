function build95_control
% 导出 1700 Hz 帧控制器，四路 I/Q 输入与九路标量输出。
root=fileparts(fileparts(mfilename('fullpath')));p=case93(200,50,1,0);
m='WA95_Fixed_Control';assert(~bdIsLoaded(m));new_system(m);cl=onCleanup(@()close_system(m,0));
ts=num2str(1/1700,17);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',ts,'StopTime','1',...
 'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
 'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
assignin(get_param(m,'ModelWorkspace'),'prlLead',p.prl);
g=plant83Graph(m);control95_kernel(g,p);
for t={'Ix','Iy','Qx','Qy'},set_param([m '/' t{1}],'SampleTime',ts,'Interpolate','off');end
g.finish();set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));rehash;
end
