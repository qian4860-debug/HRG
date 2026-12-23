function build90_opt_models(root)
% 构建第90号多版本创新原生标量模型 (4 份):
%   1. WA90_87Opt_Swap.slx      (#87-Opt 去 FIR 无延迟后台共相预对齐复比值换向自校准)
%   2. WA90_88Opt_NonMux.slx    (#88-Opt 异端单链: 复时标对齐 + 合流在线 Nom(temp86) + TX校准)
%   3. WA90_88Opt_Mux.slx       (#88-Opt 同端单链: 同电极驱检复用 + 4极共用1路 + 复时标对齐 + 在线 Nom)
%   4. WA90_88Opt_SymSlot.slx   (#88-Opt 中心对称拆槽 X(400)-Y(800)-X(400) + 联合直流9列合流投影)
if nargin<1,root=fileparts(fileparts(mfilename('fullpath')));end

% 1. WA90_87Opt_Swap
m='WA90_87Opt_Swap';mode=2;
assert(~bdIsLoaded(m),'请先关闭模型 %s',m);
p=params87(0,mode);p.frames=3400;p.omega=0;p.betaDeg=22.5;p.E0=1;p.tempC=25;p.tempRate=0;
p.skewA=0;p.skewB=0;p.fixA=0;p.fixB=0;p.align=0;p.predict=0;
p.alphaA=1;p.alphaB=1;p.betaA=0;p.betaB=0;p.repole=0;p.txA=1;p.txB=1;
p.phiTrim=0;p.dynEq=0;p.onlineSwap=1;p.cross=1;p.order0312=0;
new_system(m);shut=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),...
    'StopTime',num2str(p.frames*p.frame*p.Ts,17),'EnableMultiTasking','off',...
    'AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on','SaveTime','off',...
    'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','第90号 #87-Opt 零FIR后台共相预对齐复比值换向自校准原生模型');
ws=get_param(m,'ModelWorkspace');
for s={names90(p),coeff90(p,mode,'X'),coeff90(p,mode,'Y'),fc85_coeffs(p,mode)}
    a=s{1};for f=fieldnames(a)',assignin(ws,f{1},a.(f{1}));end
end
g=plant83Graph(m);loop90_87opt(g,p);
Simulink.BlockDiagram.arrangeSystem(m,'FullLayout','true');set_param(m,'ZoomFactor','FitSystem');
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
fprintf('Built %s.slx\n',m);clear shut

% 2-4. #88-Opt 三套单链模型
specs={ ...
    'WA90_88Opt_NonMux',  2, 0, '第90号 #88-Opt 异端单链(复时标对齐+合流在线Nom+TX校准)原生模型'; ...
    'WA90_88Opt_Mux',     3, 0, '第90号 #88-Opt 同端单链(同电极复用+4极1路+复时标对齐+在线Nom)原生模型'; ...
    'WA90_88Opt_SymSlot', 2, 1, '第90号 #88-Opt 中心对称拆槽 X(400)-Y(800)-X(400) 联合直流合流投影原生模型'};
for k=1:size(specs,1)
    m=specs{k,1};mode=specs{k,2};sym=specs{k,3};desc=specs{k,4};
    assert(~bdIsLoaded(m),'请先关闭模型 %s',m);
    p=params87(0,mode);p.frames=3400;p.omega=0;p.betaDeg=22.5;p.E0=1;p.tempC=25;p.tempRate=0;
    p.skewA=0;p.skewB=0;p.fixA=0;p.fixB=0;p.align=0;p.predict=0;
    p.alphaA=1;p.alphaB=1;p.betaA=0;p.betaB=0;p.repole=0;p.txA=1;p.txB=1;
    p.phiTrim=0;p.align88=1;p.nomTrack88=1;p.symSlot=sym;
    new_system(m);shut=onCleanup(@()close_system(m,0));
    set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),...
        'StopTime',num2str(p.frames*p.frame*p.Ts,17),'EnableMultiTasking','off',...
        'AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on','SaveTime','off',...
        'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout','Description',desc);
    ws=get_param(m,'ModelWorkspace');
    for s={names90(p),coeff90(p,mode,'X'),coeff90(p,mode,'Y'),fc85_coeffs(p,mode)}
        a=s{1};for f=fieldnames(a)',assignin(ws,f{1},a.(f{1}));end
    end
    g=plant83Graph(m);loop90_88opt(g,p,mode,sym);
    Simulink.BlockDiagram.arrangeSystem(m,'FullLayout','true');set_param(m,'ZoomFactor','FitSystem');
    set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(root,'final',[m '.slx']));
    fprintf('Built %s.slx\n',m);clear shut
end
end
