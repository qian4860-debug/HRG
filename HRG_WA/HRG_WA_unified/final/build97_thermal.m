function build97_thermal()
% 构建独立原生双速热限率执行器 WA97_ThermalSlew.slx（零总线纯标量，含 Q16 饱和与峰值遥测）。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA97_ThermalSlew';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard=onCleanup(@()close_system(m,0));
ts=num2str(1/1700,17);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',ts,'StopTime','6',...
    'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
    'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#97 双速热限率执行器（Q16，可配置步长 a97stepQ16，带内部饱和与峰值遥测）');
ws=get_param(m,'ModelWorkspace');
assignin(ws,'a97stepQ16',32768);
g=plant83Graph(m);
shape97_graph(g,'a97stepQ16');
ins=find_system(m,'SearchDepth',1,'BlockType','Inport');
for k=1:numel(ins)
    set_param(ins{k},'SampleTime',ts,'Interpolate','off');
end
g.finish();
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
rehash;
fprintf('Built %s.slx\n',m);
end
