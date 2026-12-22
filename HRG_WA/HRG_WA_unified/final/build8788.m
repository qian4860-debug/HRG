function build8788(select)
% 复制公开算法结构，保留85D全部原文件。编号1至3双链，4/5为两种分时单链，6/7为同硬件下固定投影，8为异端双链时延消融。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,select=1:8;end
load_system('simulink');
for j=select
    [pm,mode,m,single]=case8788(j,5);
    assert(~bdIsLoaded(m));
    new_system(m);c=onCleanup(@()close_system(m,0));t=pm.Ts;
    set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(t,17),...
        'StopTime',num2str(pm.frames*pm.frame*pm.Ts,17),'EnableMultiTasking','off',...
        'AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on','SaveTime','off',...
        'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
        'Description',['五电极选通与共享采集对照：' m]);
    ws=get_param(m,'ModelWorkspace');
    for t={names87(pm),coeff87(pm,mode,'X'),coeff87(pm,mode,'Y'),fc85_coeffs(pm,mode)}
        a=t{1};
        for k=fieldnames(a)',assignin(ws,k{1},a.(k{1}));end
    end
    g=plant83Graph(m);
    loop8788(g,pm,mode,single);
    g.finish();
    set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(root,'final',[m '.slx']));
    fprintf('Built %s.slx\n',m);clear c
end
end
