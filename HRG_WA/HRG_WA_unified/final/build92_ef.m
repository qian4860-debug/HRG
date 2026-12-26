function build92_ef(points)
% 原生 M2 双链载波。缺省打开固定电子失配、联合时标校正工况。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,points=[200 256];end
load_system('simulink');
for n=points
    [p,~,~]=case92(n,50,50);m=sprintf('WA92_EF_N%d',n);mode=2;desc='WA92 gated DAC16 error carry, M2';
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
    for ch='xy'
        % 仅驱动槽允许误差反馈，关窗保持量化余数，RC 状态沿用 #91。
        d=[m '/Drive/DAC' ch];a=plant83Graph(d);
        delete_line(d,'LSB/1','Nearest/1');
        a.delay('Residue',p.Ts);a.prod('Carry','Residue','gate');
        a.sum('Request','++','LSB','Carry');a.wire('Request','Nearest');
        a.sum('Remainder','+-','Request','Code');
        a.op('Switch','Freeze',{'Remainder','gate','Residue'},'Threshold','0.5');
        a.wire('Freeze','Residue');a.finish();
    end
    Simulink.BlockDiagram.arrangeSystem(m,'FullLayout','true');
    set_param(m,'ZoomFactor','FitSystem');
    set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(root,'final',[m '.slx']));
    fprintf('Built %s.slx\n',m);
    clear shut
end
end
