function build98_navcomp()
% 构建独立原生全定点导航补偿与资格校验模块 WA98_Fixed_NavComp.slx（零原生 Trigonometry）。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA98_Fixed_NavComp';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard=onCleanup(@()close_system(m,0));
ts=num2str(1/1700,17);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',ts,'StopTime','6',...
    'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
    'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#98 全定点四象限 CORDIC 25 项导航角补偿与 Q16/Q24 资格校验（零原生三角函数）');
[p,~,b]=case92(200,50,50);
cfg=names92(p,b.phase,frozen92(200,50),"clean");
ws=get_param(m,'ModelWorkspace');
for nm=fieldnames(cfg)'
    assignin(ws,nm{1},cfg.(nm{1}));
end
g=plant83Graph(m);
fixed98_navcomp_graph(g);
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
