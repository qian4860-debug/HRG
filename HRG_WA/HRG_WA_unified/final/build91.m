function build91(points)
% 原生 M2 双链载波。缺省打开固定电子失配、联合时标校正工况。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,points=[200 256 800];end
load_system('simulink');
for n=points
    [p,m]=case91(n,2,0);mode=2;desc='WA91 dual ADC16 DAC16 - thermal and phase timing';
    assert(~bdIsLoaded(m));new_system(m);shut=onCleanup(@()close_system(m,0));
    set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),...
        'StopTime',num2str(p.frames*p.frame*p.Ts,17),'EnableMultiTasking','off',...
        'AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on','SaveTime','off',...
        'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout','Description',desc);
    ws=get_param(m,'ModelWorkspace');
    for s={names91(p),coeff90(p,mode,'X'),coeff90(p,mode,'Y'),fc85_coeffs(p,mode)}
        a=s{1};for f=fieldnames(a)',assignin(ws,f{1},a.(f{1}));end
    end
    g=plant83Graph(m);
    loop91(g,p);
    Simulink.BlockDiagram.arrangeSystem(m,'FullLayout','true');
    set_param(m,'ZoomFactor','FitSystem');
    set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(root,'final',[m '.slx']));
    fprintf('Built %s.slx\n',m);
    clear shut
end
end
