function build97_nav()
% 复制 WA96_Nav_N200.slx（零改动原 119 黄金模型），构建 #97 全闭环零总线纯标量原生整机 WA97_Nav_N200.slx：
% 1) 主链带外双音由 (5,9) 升级为偶次防互调 (6,12) = (40.8, 81.6) kHz，从根源消除 2*5-9=1*f0 互调与 +85C 10 Hz 拍频；
% 2) ADC 外部逆标定升级为独立扫幅奇数 15 阶切比雪夫 Q24 (T1..T15)，并加入可切换未见非多项式压力项 a97unseen；
%    DAC 预失真在 T3 基础上叠加 1 拍因果阶跃毛刺预加重 a97glitchPre；
% 3) 热限率执行器升级为双速协同 shape97_graph（AP 慢速 1/16 C/frame + EQ 快速 1/2 C/frame = 120 帧），消除二次断角；
% 4) 主链极点反演升级为 WA97_Fixed_MainPilot（(6,12) + 单击 550 ppm -> 7/8 跃变）；
% 5) 低速方向状态机升级为 WA97_Fixed_Direction（严格冻结 zThr，272 帧 7/3 凸组合，k=0.0054, h=0.44）；
% 6) 保留原 1..76 号公开端口完全不变，新增端口 77 (fixedSatTotal) 与端口 78 (fixedPeakWord) 实时遥测全链定点饱和与峰值。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA97_Nav_N200';
assert(~bdIsLoaded(m));
assert(isfile(fullfile(root,'final','WA97_Fixed_MainPilot.slx')),'Build WA97_Fixed_MainPilot first');
assert(isfile(fullfile(root,'final','WA97_Fixed_Direction.slx')),'Build WA97_Fixed_Direction first');

scratch=tempname; mkdir(scratch);
f=fullfile(scratch,[m '.slx']);
copyfile(which('WA96_Nav_N200.slx'),f);
load_system(f);
guard=onCleanup(@()close_system(m,0));

p=case93(200,50,1,0);
af=afe91(p);
c97=coeff97(3,3,0,32768);
ws=get_param(m,'ModelWorkspace');
for nm=fieldnames(c97)'
    assignin(ws,nm{1},c97.(nm{1}));
end

base=[m '/Carrier'];

% 1) PilotCurrent 升级为偶次防互调双音 (h1=6, h2=12 -> 40.8/81.6 kHz)
w1=2*pi*6*p.f0/p.fs;
w2=2*pi*12*p.f0/p.fs;
z0=exp(-2*pi*af.fcv/p.fs);
h1Mag=abs((1-z0)/(1-z0*exp(-1j*w1)));
h2Mag=abs((1-z0)/(1-z0*exp(-1j*w2)));
pc=[base '/Acquisition/PilotCurrent'];
set_param([pc '/Ph1'],'Gain',num2str(w1,17));
set_param([pc '/Ph2'],'Gain',num2str(w2,17));
set_param([pc '/I1'],'Gain',num2str(1/(af.Rcv*h1Mag),17));
set_param([pc '/I2'],'Gain',num2str(1/(af.Rcv*h2Mag),17));

% 2) ADCA/B Transfer 新增未见非多项式压力项 a97unseen (默认 0 = WA96_sin3pi 比特同源)
for id='AB'
    sgn=1-2*(id=='B');
    z=plant83Graph([base '/Acquisition/ADC' id '/Transfer']);
    z.gain('Arg97Sin','x',4*pi);
    z.op('Trigonometry','Sin97',{'Arg97Sin'},'Operator','sin');
    z.gain('W97Sin','Sin97',0.35*sgn);
    z.gain('Arg97Atan','x',3);
    z.op('Trigonometry','Atan97',{'Arg97Atan'},'Operator','atan');
    z.gain('W97Atan','Atan97',0.30*sgn);
    z.sum('UnseenRaw97','++','W97Sin','W97Atan');
    gain(z,'UnseenSpur97','UnseenRaw97','p95_spur');
    gain(z,'Unseen97','UnseenSpur97','a97unseen');
    z.sum('Joint97','++','Joint96','Unseen97');
    delete_line(z.s,'Joint96/1','Out/3');
    z.wire('Joint97','Out',3);
    z.finish();
end

% 3) 集中摘线并替换 9 处子系统：ExternalCal(A/B), Predistort(x/y), MainPilotDemod, Actuator96(AP/EQ), MainPilot94, Motion94
targets={ ...
    [base '/Acquisition/ADCA/ExternalCal'], ...
    [base '/Acquisition/ADCB/ExternalCal'], ...
    [base '/Drive/DACx/Predistort'], ...
    [base '/Drive/DACy/Predistort'], ...
    [base '/MainPilotDemod'], ...
    [base '/Thermal/Actuator96'], ...
    [base '/ThermalEQ/Actuator96'], ...
    [base '/ThermalEQ/MainPilot94'], ...
    [m '/Motion94']};
links=detach97(targets);

replace_sub([base '/Acquisition/ADCA/ExternalCal'],@external_cal15,'A');
replace_sub([base '/Acquisition/ADCB/ExternalCal'],@external_cal15,'B');
replace_sub([base '/Drive/DACx/Predistort'],@dac_predistort97);
replace_sub([base '/Drive/DACy/Predistort'],@dac_predistort97);
replace_sub([base '/MainPilotDemod'],@fixed97_hann_graph,p);
replace_sub([base '/Thermal/Actuator96'],@shape97_graph,'a97apStep');
replace_sub([base '/ThermalEQ/Actuator96'],@shape97_graph,'a97eqStep');
clone_sub([base '/ThermalEQ/MainPilot94'],'WA97_Fixed_MainPilot');
clone_sub([m '/Motion94'],'WA97_Fixed_Direction');

restore97(links);

% 4) 补接新增的定点饱和计数与峰值字遥测标量端口至顶层端口 77 & 78
% 4a) Thermal: 导出 Actuator96/4 (sat) 与 Actuator96/5 (peak)
thPath=[base '/Thermal'];
nTh=numel(find_system(thPath,'SearchDepth',1,'BlockType','Outport'));
gTh=plant83Graph(thPath);
gTh.sizeports('Actuator96');
gTh.block('Outport','apFixedSat','Port',num2str(nTh+1),'PortDimensions','1');
gTh.block('Outport','apFixedPeak','Port',num2str(nTh+2),'PortDimensions','1');
gTh.wire('Actuator96/4','apFixedSat');
gTh.wire('Actuator96/5','apFixedPeak');
gTh.finish();

% 4b) ThermalEQ: 合并 Actuator96(4,5) 与 MainPilot94(9,10)
eqPath=[base '/ThermalEQ'];
nEq=numel(find_system(eqPath,'SearchDepth',1,'BlockType','Outport'));
gEq=plant83Graph(eqPath);
gEq.sizeports('Actuator96');
gEq.sizeports('MainPilot94');
gEq.sum('EqFixedSatSum','++','Actuator96/4','MainPilot94/9');
gEq.op('MinMax','EqFixedPeakMax',{'Actuator96/5','MainPilot94/10'},'Function','max','Inputs','2');
gEq.block('Outport','eqFixedSat','Port',num2str(nEq+1),'PortDimensions','1');
gEq.block('Outport','eqFixedPeak','Port',num2str(nEq+2),'PortDimensions','1');
gEq.wire('EqFixedSatSum','eqFixedSat');
gEq.wire('EqFixedPeakMax','eqFixedPeak');
gEq.finish();

% 4c) Carrier: 合并 MainPilotDemod(9,10) + Thermal(nTh+1,nTh+2) + ThermalEQ(nEq+1,nEq+2)
nCar=numel(find_system(base,'SearchDepth',1,'BlockType','Outport'));
gCar=plant83Graph(base);
gCar.sizeports('MainPilotDemod');
gCar.sizeports('Thermal');
gCar.sizeports('ThermalEQ');
gCar.sum('CarFixedSatSum','+++','MainPilotDemod/9',['Thermal/' num2str(nTh+1)],['ThermalEQ/' num2str(nEq+1)]);
gCar.op('MinMax','CarFixedPeakMax',{'MainPilotDemod/10',['Thermal/' num2str(nTh+2)],['ThermalEQ/' num2str(nEq+2)]},...
    'Function','max','Inputs','3');
gCar.block('Outport','carFixedSat','Port',num2str(nCar+1),'PortDimensions','1');
gCar.block('Outport','carFixedPeak','Port',num2str(nCar+2),'PortDimensions','1');
gCar.wire('CarFixedSatSum','carFixedSat');
gCar.wire('CarFixedPeakMax','carFixedPeak');
gCar.finish();

% 4d) 顶层 WA97_Nav_N200: 合并 Carrier(nCar+1,nCar+2) + Motion94(4,5) -> Outport 77 & 78
gTop=plant83Graph(m);
gTop.sizeports('Carrier');
gTop.sizeports('Motion94');
gTop.sum('FixedSatSum','++',['Carrier/' num2str(nCar+1)],'Motion94/4');
gTop.op('MinMax','FixedPeakMax',{['Carrier/' num2str(nCar+2)],'Motion94/5'},'Function','max','Inputs','2');
gTop.block('Outport','fixedSatTotal','Port','77','PortDimensions','1');
gTop.block('Outport','fixedPeakWord','Port','78','PortDimensions','1');
gTop.wire('FixedSatSum','fixedSatTotal');
gTop.wire('FixedPeakMax','fixedPeakWord');
gTop.finish();

assert(numel(find_system(m,'SearchDepth',1,'BlockType','Outport'))==78);
set_param(m,'Description','#97 parity-mod-4 (6,12) pilot, deg-15 Q24 inverse cal, dual-rate AP/EQ slew, 1-hit pole tracker, Pareto direction & full-chain fixed-point telemetry (78 scalar ports)');
set_param(m,'SimulationCommand','update');
save_system(m);
clear guard;
copyfile(f,fullfile(root,'final',[m '.slx']));
delete(f); rmdir(scratch);
rehash;
fprintf('Built %s.slx (78 scalar ports)\n',m);
end

function external_cal15(g,id)
% 独立扫幅奇数 15 阶切比雪夫 Q24 标定子图（T1..T15 递推，纯标量无 sin/atan 基）
g.input({'V'});
g.op('Saturate','X',{'V'},'LowerLimit','-1','UpperLimit','1');
g.prod('X2','X','X');
g.gain('Four','X2',4);
g.constant('Two',2);
g.constant('Three',3);
g.sum('Core3','+-','Four','Three');
g.prod('T3','Core3','X');
g.sum('TwiceT2','+-','Four','Two');

prev2='X'; prev1='T3';
for k=5:2:15
    kn=num2str(k);
    g.prod(['P' kn],'TwiceT2',prev1);
    g.sum(['T' kn],'+-',['P' kn],prev2);
    prev2=prev1;
    prev1=['T' kn];
end

degs=1:2:15;
for j=1:numel(degs)
    k=degs(j);
    src=['T' num2str(k)]; if k==1, src='X'; end
    gain(g,['D' num2str(k)],src,sprintf('a97%s%d',id,k));
end
g.sum('ErrLo','++++','D1','D3','D5','D7');
g.sum('ErrHi','++++','D9','D11','D13','D15');
g.sum('Err','++','ErrLo','ErrHi');
g.gain('Scale','Err',2^24);
g.op('Rounding','Word',{'Scale'},'Operator','round');
g.gain('Delta','Word',2^-24);
g.sum('Cal','++','V','Delta');
g.output({'Y'},{'Cal'});
end

function dac_predistort97(g)
% DAC T3 预失真 + 1 拍因果阶跃毛刺预加重（Q24 舍入）
g.input({'V'});
g.gain('Scaled','V',2);
g.op('Saturate','X',{'Scaled'},'LowerLimit','-1','UpperLimit','1');
g.prod('X2','X','X');
g.gain('Four','X2',4);
g.constant('Three',3);
g.sum('Core','+-','Four','Three');
g.prod('T3','Core','X');
gain(g,'ErrT3','T3','a96pre');
g.delay('PrevX',-1);
g.wire('X','PrevX');
g.sum('StepX','+-','X','PrevX');
gain(g,'ErrGlitch','StepX','a97glitchPre');
g.sum('Err','++','ErrT3','ErrGlitch');
g.gain('Scale','Err',2^24);
g.op('Rounding','Word',{'Scale'},'Operator','round');
g.gain('Delta','Word',2^-24);
g.sum('Cal','++','V','Delta');
g.output({'Y'},{'Cal'});
end

function clone_sub(dst,src)
assert(~bdIsLoaded(src));
load_system(which([src '.slx']));
c=onCleanup(@()close_system(src,0));
Simulink.SubSystem.deleteContents(dst);
Simulink.BlockDiagram.copyContentsToSubSystem(src,dst);
set_param(dst,'ZoomFactor','FitSystem');
end

function replace_sub(s,fn,varargin)
Simulink.SubSystem.deleteContents(s);
g=plant83Graph(s);
fn(g,varargin{:});
g.finish();
end

function links=detach97(targets)
links={}; roots=[];
for k=1:numel(targets)
    ph=get_param(targets{k},'PortHandles');
    for port=[ph.Inport(:); ph.Outport(:)]'
        h=get_param(port,'Line');
        assert(h~=-1,targets{k});
        while get_param(h,'LineParent')~=-1
            h=get_param(h,'LineParent');
        end
        if any(roots==h), continue; end
        roots(end+1)=h; %#ok<AGROW>
        src=get_param(h,'SrcPortHandle');
        dst=get_param(h,'DstPortHandle');
        assert(all(dst~=-1));
        a=get_param(src,'Parent');
        s=get_param(a,'Parent');
        i=get_param(src,'PortNumber');
        for d=dst(:)'
            b=get_param(d,'Parent');
            j=get_param(d,'PortNumber');
            links(end+1,:)={s,a,i,b,j}; %#ok<AGROW>
        end
    end
end
for h=roots
    delete_line(h);
end
end

function restore97(links)
for k=1:size(links,1)
    [s,a,i,b,j]=links{k,:};
    ph=get_param(a,'PortHandles');
    qh=get_param(b,'PortHandles');
    add_line(s,ph.Outport(i),qh.Inport(j),'autorouting','on');
end
end

function gain(g,n,x,k)
g.op('Gain',n,{x},'Gain',k,'Multiplication','Element-wise(K.*u)');
end
