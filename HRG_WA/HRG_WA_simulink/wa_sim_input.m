function in=wa_sim_input(p)
% 仿真时逐个覆盖具名常数，互不污染。修改 p.omega、p.sineAmp、p.sineW 设置角速率。
m='hrg_wa_envelope'; root=fileparts(mfilename('fullpath'));run(fullfile(root,'startup.m'));
if ~bdIsLoaded(m), load_system(fullfile(root,[m '.slx'])); end
in=Simulink.SimulationInput(m); v=wa_values(p);
for key=fieldnames(v)', in=in.setVariable(key{1},v.(key{1}),'Workspace',m); end
in=in.setModelParameter('StopTime',num2str(p.duration,17),'FixedStep',num2str(p.Ts,17));
end
