function build93_phase()
% 200 拍/周期的独立见证台架。其余采样率由同一图函数按 p.fs 重建。
root=fileparts(fileparts(mfilename('fullpath')));p=case92(200,50,50);
m='WA93_Phase';assert(~bdIsLoaded(m));load_system('simulink');
new_system(m);guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/1700,17),...
    'StopTime','4','EnableMultiTasking','off','ReturnWorkspaceOutputs','on',...
    'AlgebraicLoopMsg','error','SaveTime','off','SaveOutput','on','SaveFormat','Dataset',...
    'OutputSaveName','yout','Description','Independent paired witnesses, normalized pole & differential phase');
g=plant83Graph(m);track93_phase_graph(g,p);
names={'iA','qA','iB','qB','T_hat','enabled'};
for k=1:numel(names)
    set_param([m '/' names{k}],'SampleTime',num2str(1/1700,17),'Interpolate','off');
end
g.finish();set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
end
