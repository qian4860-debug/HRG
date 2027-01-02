function build99_guard_front()
% 构建第 99 号 Guard 全定点纯前馈前端模块 WA99_Fixed_GuardFront.slx（彻底清零 Guard 全部 8 颗原生 Trigonometry）。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA99_Fixed_GuardFront';
assert(~bdIsLoaded(m));
load_system('simulink');
new_system(m);
guard=onCleanup(@()close_system(m,0));
ts=num2str(1/1700,17);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',ts,'StopTime','6',...
    'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
    'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#99 Guard 全定点纯前馈前端：模 2pi 四象限 CORDIC S3_sensor + 无分支整数卷绕 425 帧零漂移 Phase_425（零原生三角函数）');
load_system(which('WA98_Nav_N200.slx'));
clSrc=onCleanup(@()close_system('WA98_Nav_N200',0));
srcWs=get_param('WA98_Nav_N200','ModelWorkspace');
dstWs=get_param(m,'ModelWorkspace');
keys={'axis4','wNom_1','wNom_2','wNom_3','wNom_4','wNom_5','wSlp_1','wSlp_2','wSlp_3','wSlp_4','wSlp_5'};
for k=1:numel(keys)
    assignin(dstWs,keys{k},getVariable(srcWs,keys{k}));
end
clear clSrc;
g=plant83Graph(m);
fixed99_guard_front_graph(g,1/1700);
ins=find_system(m,'SearchDepth',1,'BlockType','Inport');
for k=1:numel(ins)
    set_param(ins{k},'SampleTime',ts,'Interpolate','off');
end
g.finish();
assert(isempty(find_system(m,'BlockType','Trigonometry')),'Trigonometry found in WA99_Fixed_GuardFront!');
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
rehash;
fprintf('Built %s.slx (0 Trigonometry)\n',m);
end
