function build95_fixed_readout
% 建立定点均衡、全通和双音积分的逐拍验证模型。
% Independent fast-rate fixture using exactly the graph installed in Nav.
root=fileparts(fileparts(mfilename('fullpath')));
p=case93(200,50,1,0); m='WA95_Fixed_Readout';assert(~bdIsLoaded(m));
load_system('simulink');new_system(m);guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),...
    'StopTime','.01','EnableMultiTasking','off','ReturnWorkspaceOutputs','on',...
    'AlgebraicLoopMsg','error','SaveTime','off','SaveOutput','on',...
    'SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#95-A one dynamic equalizer, one allpass, parallel Hann-squared I/Q');
g=plant83Graph(m);
inputs={'uA','uB','alpha','beta','repole','apCoeff','tick','reset'};
g.input(inputs);
for k=1:numel(inputs)
    set_param([m '/' inputs{k}],'SampleTime',num2str(p.Ts,17),'Interpolate','off');
end
g.sub('Equalize',@fixed95_filter_graph,p,false);g.link('Equalize','uA','alpha','beta','repole');
g.sub('AllPass',@fixed95_filter_graph,p,true);g.link('AllPass','Equalize','apCoeff');
g.sub('Pilot',@fixed95_hann_graph,p);g.link('Pilot','uA','uB','tick','reset');
out={'Equalize','AllPass'};
for k=1:8
    out{end+1}=g.op('ZeroOrderHold',['Hold' num2str(k)],{['Pilot/' num2str(k)]},'SampleTime',num2str(p.Ts,17));
end
g.output({'v','y','IA1','QA1','IA2','QA2','IB1','QB1','IB2','QB2'},out);
g.finish();set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
fprintf('Built %s.slx\n',m);
end
