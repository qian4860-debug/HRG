function build89(id)
% 缺省打开全电子失配双链联合辨识补偿。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,id=13;end
load_system('simulink');
mode=2;
[pm,~,m]=case89(id,0);
assert(~bdIsLoaded(m));
new_system(m);c=onCleanup(@()close_system(m,0));t=pm.Ts;
set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(t,17),...
    'StopTime',num2str(pm.frames*pm.frame*pm.Ts,17),'EnableMultiTasking','off',...
    'AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on','SaveTime','off',...
    'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description',['M2 复传递与时延校正 ' m]);
ws=get_param(m,'ModelWorkspace');
for t={names89(pm),coeff87(pm,mode,'X'),coeff87(pm,mode,'Y'),fc85_coeffs(pm,mode)}
    a=t{1};
    for k=fieldnames(a)',assignin(ws,k{1},a.(k{1}));end
end
g=plant83Graph(m);
loop89(g,pm);
g.finish();
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
fprintf('Built %s.slx\n',m);clear c
end
