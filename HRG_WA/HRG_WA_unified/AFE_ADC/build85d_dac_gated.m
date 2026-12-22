function build85d_dac_gated()
% 生成第85D号槽门控带通误差反馈快DAC原生子图 FastDAC_DEF12_Gated.slx。
here=fileparts(mfilename('fullpath'));
m='FastDAC_DEF12_Gated';p=afeConvPara();
assert(~bdIsLoaded(m),'请先关闭 %s',m);
new_system(m);shut=onCleanup(@()close_system(m,0)); %#ok<NASGU>
T=num2str(p.Ts,17);
set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',T,...
    'StopTime',num2str(10*p.Ts,17),'EnableMultiTasking','off','AlgebraicLoopMsg','error',...
    'ReturnWorkspaceOutputs','on','SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','第85D号槽门控12-bit带通误差反馈快DAC(TDM-SG-DEF12)，消除TDM空窗振铃与带内折叠。');
g=plant83Graph(m);
dac85d_gated_graph(g);
g.finish();
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(here,[m '.slx']));
fprintf('Built %s.slx\n',m);
end
