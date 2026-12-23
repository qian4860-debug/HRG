function build90_models(root)
% 构建第90号三模式原生标量联合载波模型：
%   1. WA90_Continuous_Joint.slx  (Mode 1 连续双链 + 共相归零 + temp86 动态热均衡)
%   2. WA90_NonMux_Joint.slx      (Mode 2 分时不复用双链 + 共相归零 + temp86 动态热均衡 + 2x2 MIMO)
%   3. WA90_TDM_Mux_Joint.slx     (Mode 3 分时复用双链 + 共相归零 + temp86 动态热均衡 + Cp(T) 自适应)
if nargin<1,root=fileparts(fileparts(mfilename('fullpath')));end
specs={ ...
    1,'WA90_Continuous_Joint','第90号 Mode 1 连续双链共相归零与temp86热均衡原生模型'; ...
    2,'WA90_NonMux_Joint','第90号 Mode 2 分时不复用双链全角共相归零、temp86热均衡与2x2 MIMO原生模型'; ...
    3,'WA90_TDM_Mux_Joint','第90号 Mode 3 分时复用双链共相归零、temp86热均衡与Cp(T)自适应原生模型'};
for k=1:size(specs,1)
    mode=specs{k,1};m=specs{k,2};desc=specs{k,3};
    assert(~bdIsLoaded(m),'请先关闭模型 %s',m);
    p=params87(0,mode);
    p.frames=3400;p.omega=0;p.betaDeg=22.5;p.E0=1;p.tempC=25;p.tempRate=0;
    p.skewA=0;p.skewB=0;p.fixA=0;p.fixB=0;p.align=0;p.predict=0;
    p.alphaA=1;p.alphaB=1;p.betaA=0;p.betaB=0;p.repole=0;p.txA=1;p.txB=1;
    p.phiTrim=0;p.dynEq=0;p.fcA0=20000;p.gA0=1;p.tcA=0.002;p.fcB0=20000;p.gB0=1;p.tcB=0.002;
    p.xAB=0;p.xBA=0;p.m11=1;p.m12=0;p.m21=0;p.m22=1;p.cpTc=0;p.bleedAdapt=0;p.tSlope=-0.17;

    new_system(m);shut=onCleanup(@()close_system(m,0));
    set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),...
        'StopTime',num2str(p.frames*p.frame*p.Ts,17),'EnableMultiTasking','off',...
        'AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on','SaveTime','off',...
        'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout','Description',desc);
    ws=get_param(m,'ModelWorkspace');
    for s={names90(p),coeff90(p,mode,'X'),coeff90(p,mode,'Y'),fc85_coeffs(p,mode)}
        a=s{1};for f=fieldnames(a)',assignin(ws,f{1},a.(f{1}));end
    end
    g=plant83Graph(m);
    loop90_joint(g,p,mode);
    Simulink.BlockDiagram.arrangeSystem(m,'FullLayout','true');
    set_param(m,'ZoomFactor','FitSystem');
    set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(root,'final',[m '.slx']));
    fprintf('Built %s.slx\n',m);
    clear shut
end
end
