function build_envelope82(root,p)
% 对齐 Gyro 的表头、检测、三环、执行器和导航分区。闭环内无打包和解释函数。
if nargin<1,root=fileparts(fileparts(mfilename('fullpath')));end
if nargin<2,p=wa_parameters();end
load_system('simulink'); m='hrg_wa_envelope';
assert(~bdIsLoaded(m),'请先保存并关闭包络模型'); new_system(m);
bye=onCleanup(@()close_system(m,0));
set_param(m,'Solver','ode4','SolverType','Fixed-step','FixedStep','wa_Ts',...
    'StopTime','wa_duration','SaveOutput','off','ReturnWorkspaceOutputs','on',...
    'AlgebraicLoopMsg','error','SignalInfNanChecking','error','ZoomFactor','FitSystem',...
    'Description','全角压电表头慢包络验证。独立标量 I/Q、三条连续 PI 回路和离散 Bryan 导航。参数为工程假设。');
v=wa_values(p); init(m,v);
% 顶层。表头在中心，X/Y 拾振向右，驱动由下向左返回，PLL 经积分回到本振。
part(m,'Resonator',[385 170 565 395],@head);
part(m,'SenseIQ',[750 170 915 395],@sense);
part(m,'Stokes',[1070 180 1230 390],@observables);
part(m,'Navigation',[1445 205 1615 365],@navigate);
part(m,'LoopErrors',[1070 590 1230 855],@errors,'left');
part(m,'Drive',[380 550 560 910],@drive,'left');
part(m,'EnergyPI',[750 590 910 655],@(s)piCell(s,'energy','wa_energyLimit'),'left');
part(m,'QuadPI',[750 704 910 769],@(s)piCell(s,'quad','wa_quadLimit'),'left');
part(m,'PLL',[750 818 910 883],@(s)piCell(s,'pll','wa_pllLimitHz'),'left');
for k=1:4
    path82(m,'Drive',k,'Resonator',k,355-24*k);
    path82(m,'Resonator',k,'SenseIQ',k,600+18*k);
    path82(m,'SenseIQ',k,'Stokes',k,1055-18*k);
    % 在检测线分支，四个反馈通道穿过 PI 上方的留白区。
    branch82(m,'SenseIQ',k,1045-18*k,'Drive',k,525-23*k,568+17*k);
end
for k=1:5, path82(m,'Stokes',k,'LoopErrors',k,1390-24*k); end
for k=1:3
    n={'EnergyPI','QuadPI','PLL'};path82(m,'LoopErrors',k,n{k},1,1040-20*k);
end
for k=1:3, line82(m,'LoopErrors/4',n{k},2);end
path82(m,'EnergyPI',1,'Drive',5,652);path82(m,'QuadPI',1,'Drive',6,674);
place(m,'Math Operations/Gain','Hz_to_rad',[686 980 760 1020],'Gain','2*pi','Orientation','left');
place(m,'Continuous/Integrator','NCO_phase',[460 978 504 1022],'Orientation','left');
path82(m,'PLL',1,'Hz_to_rad',1,725,932,800);
line82(m,'Hz_to_rad','NCO_phase',1);
path82(m,'NCO_phase',1,'SenseIQ',5,340,946,703);
branch82(m,'NCO_phase',1,703,'Drive',7,946,703);
constAt(m,'Rate','wa_omega',42,90); constAt(m,'Temperature','wa_temperature',65,352);
constAt(m,'Virtual','wa_virtualRate',1410,883);
set_param([m '/Virtual'],'Orientation','left');
place(m,'Sources/Sine Wave','Rate_sine',[60 222 120 265],'Amplitude','wa_sineAmp','Frequency','wa_sineW');
place(m,'Math Operations/Sum','Rate_total',[186 152 214 194],'Inputs','++');
line82(m,'Rate','Rate_total',1);line82(m,'Rate_sine','Rate_total',2);
path82(m,'Rate_total',1,'Resonator',5,235);line82(m,'Temperature','Resonator',6);
path82(m,'Virtual',1,'Drive',8,1350);line82(m,'Virtual','Navigation',4);
line82(m,'Stokes/1','Navigation',1);line82(m,'Stokes/3','Navigation',2);line82(m,'Stokes/4','Navigation',3);
for k=1:4
    names={'angle_rad','rate_rad_s','observation_ok','rim_rad'};
    y=195+54*(k-1);
    place(m,'built-in/Outport',names{k},[1710 y 1740 y+14],'Port',num2str(k));
    line82(m,src('Navigation',k),names{k},1);
end
set_param(m,'SaveOutput','on','OutputSaveName','yout','SaveFormat','Dataset');
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,[m '.slx']));
print(['-s' m],'-dpng','-r115',fullfile(root,'envelope_diagram.png'));
% 子系统独立试验件由同一个生成器导出，可单独打开检查内部接线。
for row={'Resonator','Heading';'SenseIQ','sense';'Stokes','sense';'EnergyPI','drive';...
        'QuadPI','orthogonal';'PLL','drive';'Drive','drive';'Navigation','final'}'
    tag=['wa82_' row{1}]; assert(~bdIsLoaded(tag)); new_system(tag);
    g=onCleanup(@()close_system(tag,0)); init(tag,v);
    Simulink.SubSystem.copyContentsToBlockDiagram([m '/' row{1}],tag);
    set_param(tag,'Solver','ode4','SolverType','Fixed-step','FixedStep','wa_Ts',...
        'StopTime','0.1','ZoomFactor','FitSystem');
    set_param(tag,'SimulationCommand','update');
    folder=fullfile(root,row{2}); if ~isfolder(folder), mkdir(folder); end
    save_system(tag,fullfile(folder,[tag '.slx'])); clear g
end
clear bye
end

function init(m,v)
ws=get_param(m,'ModelWorkspace');
for key=fieldnames(v)', assignin(ws,key{1},v.(key{1})); end
end

function head(s)
% 四个积分器分别存储 X、Y 的同相与正交包络，进动只在这里作用于物理态。
ins(s,{'FxI','FyI','FxQ','FyQ','Omega','Temp'});
x={'XI','YI','XQ','YQ'}; w={'FxI','FyI','FxQ','FyQ'};
for k=1:4
    q=x{k}; op(s,'Continuous/Integrator',q,{},'InitialCondition',[lower(q(1)) q(2) '0']);
    mul(s,['Sq' q],q,q); tap(s,q,['z' q]);
end
add(s,'Power','++++','SqXI','SqYI','SqXQ','SqYQ');
gain(s,'Duffing','Power','wa_duffingHz'); con(s,'RefT','wa_referenceTemperature');
add(s,'DeltaT','+-','Temp','RefT');gain(s,'Thermal','DeltaT','wa_f0*wa_temperatureCoeff');
con(s,'Offset','wa_detuningHz'); add(s,'DeltaF','+++','Offset','Thermal','Duffing');
gain(s,'Rad','DeltaF','2*pi');con(s,'Split','kxx');
add(s,'HX','++','Rad','Split');add(s,'HY','+-','Rad','Split');
gain(s,'Precession','Omega','2*wa_bryan'); con(s,'Cross','gxy');
add(s,'XY','++','Cross','Precession');add(s,'YX','+-','Cross','Precession');
for k=1:4
    b=x{k}; cross=x{bitxor(k-1,1)+1}; q=x{bitxor(k-1,2)+1}; qc=x{bitxor(k-1,3)+1};
    if mod(k,2), damp='gxx'; rate='XY'; freq='HX'; else,damp='gyy';rate='YX';freq='HY';end
    gain(s,['Loss' b],b,damp); mul(s,['Turn' b],rate,cross);
    mul(s,['Shift' b],freq,q);gain(s,['Skew' b],qc,'kxy');
    if k<3, signs='++--+';else, signs='+++++';end
    add(s,['Dot' b],signs,['Loss' b],['Turn' b],['Shift' b],['Skew' b],w{k});
    line82(s,['Dot' b],b,1);
end
outs(s,{'xI','yI','xQ','yQ'},x);
end

function sense(s)
% 先作两路独立的检测矩阵乘加，再作各自带相位误差的同步检波。
ins(s,{'XI','YI','XQ','YQ','psi'});
for j=1:2
    a=char('X'+j-1); b=['Detect' a]; part(s,b,[390 150*j 545 150*j+96],@(q)detector(q,a));
    for k=1:2
        branch=char('I'+8*(k-1)); nm=[a branch];
        gain(s,['Xto' nm],['X' branch],sprintf('m%d1',j));
        gain(s,['Yto' nm],['Y' branch],sprintf('m%d2',j));
        add(s,['Sum' nm],'++',['Xto' nm],['Yto' nm]);line82(s,['Sum' nm],b,k);
        tap(s,src(b,k),['sense' nm]);
    end
    line82(s,'psi',b,3);
end
tap(s,'psi','psi_rad');
outs(s,{'Ix','Iy','Qx','Qy'},{'DetectX/1','DetectY/1','DetectX/2','DetectY/2'});
end

function detector(s,a)
ins(s,{'I','Q','LO'});con(s,'PhaseBias',['phase' a]);add(s,'Phi','++','LO','PhaseBias');
trig(s,'C','cos','Phi');trig(s,'S','sin','Phi');
mul(s,'Ic','I','C');mul(s,'Qs','Q','S');mul(s,'Qc','Q','C');mul(s,'Is','I','S');
add(s,'Re','++','Ic','Qs'); add(s,'Im','+-','Qc','Is');
mul(s,'Re2','Re','Re');mul(s,'Im2','Im','Im');add(s,'P','++','Re2','Im2');
gain(s,'Cubic','P','0.75*wa_detectCubic');con(s,'One','1');add(s,'Scale','++','One','Cubic');
con(s,'UseBits','wa_iqBits');
for n={'Re','Im'}
    a=n{1}; mul(s,['Amp' a],a,'Scale');
    op(s,'Discontinuities/Saturation',['Clip' a],{['Amp' a]},'UpperLimit','wa_iqFullScale','LowerLimit','-wa_iqFullScale');
    gain(s,['Code' a],['Clip' a],'quantScale');
    op(s,'Math Operations/Rounding Function',['Round' a],{['Code' a]},'Operator','round');
    gain(s,['Q' a],['Round' a],'1/quantScale');
    choose(s,['Use' a],['Q' a],'UseBits',['Amp' a]);
end
outs(s,{'iOut','qOut'},{'UseRe','UseIm'});
end

function observables(s)
% 从两条检测轴得到能量、正交、驻波两分量及 PLL 相差。
ins(s,{'Ix','Iy','Qx','Qy'});
for a={'Ix','Iy','Qx','Qy'},mul(s,[a{1} '2'],a{1},a{1});end
add(s,'Ex','++','Ix2','Qx2'); add(s,'Ey','++','Iy2','Qy2');
add(s,'Energy','++','Ex','Ey'); add(s,'Difference','+-','Ex','Ey');
mul(s,'IQ','Ix','Qy');mul(s,'QI','Qx','Iy');add(s,'Area','+-','IQ','QI');gain(s,'Quadrature','Area','2');
mul(s,'II','Ix','Iy');mul(s,'QQ','Qx','Qy');add(s,'Dot','++','II','QQ');gain(s,'Cross','Dot','2');
mul(s,'XX','Ix','Qx');mul(s,'YY','Iy','Qy');add(s,'Sum','++','XX','YY');gain(s,'L','Sum','2');
add(s,'Real2','+-+-','Ix2','Qx2','Iy2','Qy2'); trig(s,'Arg','atan2','L','Real2');gain(s,'Phase','Arg','0.5');
signals={'Energy','Quadrature','Difference','Cross','Phase'};
for k=1:5,tap(s,signals{k},['obs' signals{k}]);end
outs(s,{'E','Q','R','S','phi'},signals);
end

function errors(s)
ins(s,{'E','Q','R','S','phi'}); con(s,'Target','wa_energyTarget');con(s,'Emin','wa_energyThreshold');
add(s,'EnergyDiff','+-','Target','E'); op(s,'Math Operations/MinMax','SafeE',{'E','Emin'},'Function','max','Inputs','2');
op(s,'Math Operations/Product','Ratio',{'Q','SafeE'},'Inputs','*/'); gain(s,'QuadDiff','Ratio','-1');
checkLevel(s,'>=');con(s,'Enable','wa_loopEnable');logic(s,'OK','AND','Enable','Strong');
outs(s,{'errE','errQ','errPhi','Go'},{'EnergyDiff','QuadDiff','phi','OK'});
end

function checkLevel(s,cmp)
mul(s,'R2','R','R');mul(s,'S2','S','S');add(s,'Level2','++','R2','S2');
op(s,'Math Operations/Sqrt','Level',{'Level2'});con(s,'Min','wa_angleThreshold');
op(s,'Logic and Bit Operations/Relational Operator','AngleOK',{'Level','Min'},'Operator',cmp);
op(s,'Logic and Bit Operations/Relational Operator','EnergyOK',{'E','Emin'},'Operator',cmp);
logic(s,'Strong','AND','AngleOK','EnergyOK');
end

function piCell(s,pref,lim)
% 每环独立比例、积分、限幅与抗饱和回差。两处使能保证失效时积分器保持。
ins(s,{'error','enable'});con(s,'Stop','0');
gain(s,'P','error',['wa_' pref 'Kp']);gain(s,'I','error',['wa_' pref 'Ki']);
op(s,'Continuous/Integrator','Memory',{}); add(s,'Request','++','P','Memory');
op(s,'Discontinuities/Saturation','Clamp',{'Request'},'UpperLimit',lim,'LowerLimit',['-' lim]);
add(s,'Excess','+-','Clamp','Request');gain(s,'BackCalc','Excess','wa_antiWindup');
add(s,'Change','++','I','BackCalc');choose(s,'Gate','Change','enable','Stop');line82(s,'Gate','Memory',1);
choose(s,'Output','Clamp','enable','Stop');tap(s,'Output',['cmd_' pref]);outs(s,{'command'},{'Output'});
end

function drive(s)
% 正交方向和虚拟进动的符号由模态轴决定。执行矩阵和参考旋转放在最后。
ins(s,{'Ix','Iy','Qx','Qy','energy','quad','psi','virtual'});
gain(s,'VirtualRate','virtual','2*wa_bryan');
names={'Ix','Iy','Qx','Qy'}; xy={'XI','YI','XQ','YQ'}; sig={'+++','+--','+-+','++-'};
for k=1:4
    a=xy{k}; mul(s,['Drive' a],names{k},'energy');
    mul(s,['Quad' a],names{5-k},'quad');mul(s,['Turn' a],names{bitxor(k-1,1)+1},'VirtualRate');
    add(s,a,sig{k},['Drive' a],['Quad' a],['Turn' a]);
end
trig(s,'C','cos','psi');trig(s,'S','sin','psi');
for k=1:2
    a=char('X'+k-1);
    for k2=1:2
        z=char('I'+8*(k2-1)); b=[a z];
        gain(s,['FromX' b],['X' z],sprintf('d%d1',k));
        gain(s,['FromY' b],['Y' z],sprintf('d%d2',k));
        add(s,['Mix' b],'++',['FromX' b],['FromY' b]);
        mul(s,['Cos' b],['Mix' b],'C');mul(s,['Sin' b],['Mix' b],'S');
    end
    add(s,['Out' a 'I'],'+-',['Cos' a 'I'],['Sin' a 'Q']);
    add(s,['Out' a 'Q'],'++',['Sin' a 'I'],['Cos' a 'Q']);
end
outs(s,{'FxI','FyI','FxQ','FyQ'},{'OutXI','OutYI','OutXQ','OutYQ'});
end

function navigate(s)
% 独立采样和四个标量状态寄存器。观测重获时只更新参考角。
ins(s,{'energy','diff','cross','virtual'});
u={'energy','diff','cross','virtual'}; y={'E','R','S','V'};
for k=1:4,op(s,'Discrete/Zero-Order Hold',y{k},u(k),'SampleTime','wa_Ts');end
con(s,'Emin','wa_energyThreshold');checkLevel(s,'>');trig(s,'Phi','atan2','S','R');
gain(s,'Rim','Phi','0.25');
state={'PrevPhi','PrevAngle','PrevRate','Locked'};
for k=1:4, op(s,'Discrete/Unit Delay',state{k},{},'SampleTime','wa_Ts','InitialCondition','0');end
logic(s,'Track','AND','Strong','Locked');
choose(s,'Anchor','Phi','Strong','PrevPhi');add(s,'Diff','+-','Phi','PrevPhi');
trig(s,'Sin','sin','Diff');trig(s,'Cos','cos','Diff');trig(s,'Delta','atan2','Sin','Cos');
gain(s,'Bryan','Delta','-1/(4*wa_bryan)');gain(s,'VirtualStep','V','wa_Ts');
add(s,'Inc','+-','Bryan','VirtualStep'); add(s,'AngleSum','++','PrevAngle','Inc');
gain(s,'Speed','Inc','1/wa_Ts');add(s,'Residual','+-','Speed','PrevRate');
gain(s,'LowPass','Residual','wa_invRate');add(s,'RateSum','++','PrevRate','LowPass');
choose(s,'Angle','AngleSum','Track','PrevAngle');choose(s,'Rate','RateSum','Track','PrevRate');
next={'Anchor','Angle','Rate','Strong'};
for k=1:4,line82(s,next{k},state{k},1);end
outs(s,{'angle','rate','valid','theta'},{'Angle','Rate','Strong','Rim'});
end

function part(s,n,pos,fn,orient)
if nargin<5,orient='right';end
place(s,'built-in/Subsystem',n,pos,'Orientation',orient);
p=[s '/' n];fn(p);Simulink.BlockDiagram.arrangeSystem(p);
set_param(p,'ZoomFactor','FitSystem');
end
function ins(s,names)
for k=1:numel(names)
    place(s,'built-in/Inport',names{k},[20 60*k 50 60*k+14],'Port',num2str(k),'PortDimensions','1');
end
end
function outs(s,names,signals)
for k=1:numel(names)
    place(s,'built-in/Outport',names{k},[1650 60*k 1680 60*k+14],'Port',num2str(k));
    line82(s,signals{k},names{k},1);
end
end
function tap(s,x,n)
op(s,'Sinks/To Workspace',['log_' n],{x},'VariableName',n,'SaveFormat','Timeseries');
end
function place(s,type,n,pos,varargin)
if ~startsWith(type,'built-in'), type=['simulink/' type]; end
add_block(type,[s '/' n],'Position',pos,varargin{:});
end
function op(s,t,n,in,varargin)
i=numel(find_system(s,'SearchDepth',1,'Type','Block'));x=130+mod(i,8)*155;y=50+floor(i/8)*92;
place(s,t,n,[x y x+66 y+42],varargin{:});
for k=1:numel(in),line82(s,in{k},n,k);end
end
function n=src(n,k)
n=[n '/' num2str(k)];
end
function line82(s,a,b,k)
if ~contains(a,'/'),a=src(a,1);end
add_line(s,a,src(b,k),'autorouting','on');
end
function gain(s,n,a,v)
op(s,'Math Operations/Gain',n,{a},'Gain',v);
end
function con(s,n,v)
op(s,'Sources/Constant',n,{},'Value',v);
end
function constAt(s,n,v,x,y)
% 独立的一维曲线源。公共时间只作为静态断点，每个子系统始终输出一个实数。
part(s,n,[x y x+110 y+38],@(p)curve(p,v));
end
function curve(s,v)
place(s,'Sources/Clock','Seconds',[40 62 70 92]);
place(s,'Lookup Tables/1-D Lookup Table','Profile',[140 48 255 106],...
    'BreakpointsForDimension1','wa_profileTime','Table',[v '_table'],'ExtrapMethod','Clip');
place(s,'built-in/Outport','value',[320 70 350 84]);
line82(s,'Seconds','Profile',1);line82(s,'Profile','value',1);
end
function mul(s,n,a,b)
op(s,'Math Operations/Product',n,{a,b},'Inputs','**');
end
function add(s,n,signs,varargin)
op(s,'Math Operations/Sum',n,varargin,'Inputs',signs);
end
function choose(s,n,a,c,b)
op(s,'Signal Routing/Switch',n,{a,c,b},'Criteria','u2 ~= 0');
end
function trig(s,n,t,varargin)
op(s,'Math Operations/Trigonometric Function',n,varargin,'Operator',t);
end
function logic(s,n,t,varargin)
op(s,'Logic and Bit Operations/Logical Operator',n,varargin,'Operator',t,'Inputs',num2str(numel(varargin)));
end

function path82(s,a,i,b,k,x,y,z)
% 每条反馈线有自己的转向位置，避免平行线重合。
p=get_param([s '/' a],'PortHandles'); q=get_param([s '/' b],'PortHandles');
u=get_param(p.Outport(i),'Position'); v=get_param(q.Inport(k),'Position');
pts=[u;x u(2)];
if nargin>6, pts=[pts;x y;z y];x=z;end
add_line(s,[pts;x v(2);v]);
end
function branch82(s,a,i,x,b,k,y,z)
p=get_param([s '/' a],'PortHandles'); q=get_param([s '/' b],'PortHandles');
u=get_param(p.Outport(i),'Position'); v=get_param(q.Inport(k),'Position');
if strcmp(a,'NCO_phase')
    add_line(s,[x v(2);v]);
else
    add_line(s,[x u(2);x y;z y;z v(2);v]);
end
end
