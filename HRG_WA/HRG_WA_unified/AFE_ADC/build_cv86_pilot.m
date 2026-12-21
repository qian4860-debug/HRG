function build_cv86_pilot()
% 独立测试帧级校准支路。原生总图复用同一生成函数。
root=fileparts(fileparts(mfilename('fullpath')));
p=carrier85_params();m='CV_Pilot86';assert(~bdIsLoaded(m));load_system('simulink');
new_system(m);done=onCleanup(@()close_system(m,0)); %#ok<NASGU>
set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts*p.frame,17),...
    'StopTime','1','EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
    'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
g=plant83Graph(m);cv86_pilot(g,p);g.finish();
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'AFE_ADC',[m '.slx']));
end
