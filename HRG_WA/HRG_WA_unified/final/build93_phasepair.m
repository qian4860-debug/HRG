function build93_phasepair()
% 独立双频探针，未接入主闭环。
root=fileparts(fileparts(mfilename('fullpath')));p=case92(200,50,50);
m='WA93_PhasePair';assert(~bdIsLoaded(m));load_system('simulink');
new_system(m);guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/1700,17),...
    'StopTime','4','EnableMultiTasking','off','ReturnWorkspaceOutputs','on',...
    'AlgebraicLoopMsg','error','SaveTime','off','SaveOutput','on','SaveFormat','Dataset',...
    'OutputSaveName','yout','Description','Post hoc dual-tone witness: pole shift and pure delay separation');
g=plant83Graph(m);track93_phasepair_graph(g,p);
names={'IA','QA','IA3','QA3','IB','QB','IB3','QB3','T_hat'};
for k=1:numel(names)
    set_param([m '/' names{k}],'SampleTime',num2str(1/1700,17),'Interpolate','off');
end
g.finish();set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
end
