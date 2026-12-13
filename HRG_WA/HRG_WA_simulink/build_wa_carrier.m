function file=build_wa_carrier(root,p,omega,acc,temp,fx,fy)
% 完整载波双模态。上下两条反向信号链均按 受力→加速度→速度→位移 展开。
% 自阻尼、回复力各走一条独立负反馈。两侧交叉项只交换对方位移与速度。
% 可选七参数调用生成独立变速模型，建议 root 传空以写入临时目录。
% omega、acc、temp、fx、fy 各为一个常数或 [时间秒 值] 两列样本，线性插值。
% 角速度 rad/s、角加速度 rad/s²、温度 ℃、单位质量 X/Y 受力独立提供。
dynamic=nargin==7;
assert(nargin<=2 || dynamic,'变速试验请分别给出五路输入。');
if dynamic && isempty(root),root=tempname;mkdir(root);end
if nargin<1 || isempty(root), root=fileparts(mfilename('fullpath')); end
if nargin<2, p=wa_parameters(); end
m='hrg_wa_carrier';waves=[];
if dynamic
    m='hrg_wa_carrier_wave';
    assert(isscalar(p.duration) && isfinite(p.duration) && p.duration>0);
    waves=struct('omega',omega,'acc',acc,'temp',temp,'fx',fx,'fy',fy);
end
file=fullfile(root,[m '.slx']);
assert(~bdIsLoaded(m),'请先保存并关闭打开的载波模型。');
load_system('simulink'); new_system(m);
done=onCleanup(@()close_system(m,0));
set_param(m,'SolverType','Fixed-step','Solver','ode4','FixedStep','wa_fullStep',...
    'StopTime','0.05','SaveOutput','on','OutputSaveName','yout','SaveFormat','Dataset',...
    'ReturnWorkspaceOutputs','on','SignalLogging','off','Description',...
    '全角载波机械参考。上下两轴采用独立连续积分，双向耦合。输出 x、y、vx、vy。');
v=wa_carrier_values(p,0,0,0); ws=get_param(m,'ModelWorkspace'); names=fieldnames(v);
for k=1:numel(names), assignin(ws,names{k},v.(names{k})); end
if dynamic
    set_param(m,'StopTime',num2str(p.duration,17));
    for f=fieldnames(waves)'
        n=f{1};u=waves.(n);
        assert(isnumeric(u) && isreal(u) && all(isfinite(u(:))),'%s 必须为有限实数',n);
        if isscalar(u),u=[0 double(u);p.duration double(u)];end
        assert(ismatrix(u) && size(u,2)==2 && size(u,1)>=2 && all(diff(double(u(:,1)))>0) ...
            && u(1,1)<=0 && u(end,1)>=p.duration,'%s 采样时刻须严格递增并覆盖整个仿真区间',n);
        assignin(ws,['wa_t_' n],double(u(:,1).'));
        assignin(ws,['wa_u_' n],double(u(:,2).'));
    end
end
% 标量增益直接引用模型工作区中独立的物理量，改温度或轴向后重新计算。
w='(2*pi*(wa_f0+wa_detuningHz+wa_f0*wa_temperatureCoeff*(wa_temperature-wa_referenceTemperature)))';
a='sqrt(wa_initialEnergy/(1+wa_initialQuadRatio^2))';
b=['(2*pi*wa_f0*wa_initialQuadRatio*' a ')'];
axisLoop(m,'X','Y',false,w,[a '*cos(2*wa_initialTheta)'],[b '*sin(2*wa_initialTheta)'],dynamic);
axisLoop(m,'Y','X',true,w,[a '*sin(2*wa_initialTheta)'],['-' b '*cos(2*wa_initialTheta)'],dynamic);
% 四个独立的标量日志端口。位置的端口号在前，速度在后。
out(m,'x',1,[1330 213 1360 227],'right','DisplacementX');
out(m,'y',2,[240 633 270 647],'left','DisplacementY');
out(m,'vx',3,[765 328 795 342],'left','VelocityX');
out(m,'vy',4,[805 518 835 532],'right','VelocityY');
% X 接收 +4BΩ vy 和 +2Bα y，Y 接收反号项。两边按图面的位置排列端口。
crossWire(m,'X','Y'); crossWire(m,'Y','X');
set_param(m,'Location',[20 35 1520 925],'ZoomFactor','FitSystem');
set_param(m,'SimulationCommand','update');
save_system(m,file);
if ~dynamic,print(['-s' m],'-dpng','-r125',fullfile(root,'carrier_diagram.png'));end
end

function axisLoop(m,L,other,rev,w,x0,v0,dynamic)
% 沿中心旋转 180° 放置 Y 轴。确保两条状态反馈以同一局部拓扑呈现。
if rev
    along='left'; back='right'; side='down'; d='-'; k='+'; sign='-';
    forceOrder='++|'; fbOrder='|+-'; forward=2; returnPort=1;
else
    along='right'; back='left'; side='up'; d='+'; k='-'; sign='';
    forceOrder='|++'; fbOrder='-+|'; forward=1; returnPort=2;
end
name=@(base)[base L];
source(m,name('Force'),pos(282,220,76,32,rev),along,['wa_f' lower(L)],dynamic);
blk(m,'Math Operations/Sum',name('ForceSum'),pos(480,220,30,30,rev),along,...
    'Inputs',forceOrder,'IconShape','round','ShowName','off');
for z={'StiffnessSum','DampingSum'}
    x=610+125*strcmp(z{1},'DampingSum');
    blk(m,'Math Operations/Sum',name(z{1}),pos(x,220,30,30,rev),along,...
        'Inputs',fbOrder,'IconShape','round','ShowName','off');
end
blk(m,'Continuous/Integrator',name('Velocity'),pos(875,220,54,50,rev),along,'InitialCondition',v0);
blk(m,'Continuous/Integrator',name('Displacement'),pos(1090,220,54,50,rev),along,'InitialCondition',x0);
blk(m,'Math Operations/Gain',name('Damping'),pos(840,135,86,44,rev),back,...
    'Gain',['2*wa_gamma' d 'wa_dgamma*cos(4*wa_dampingAxis)']);
if dynamic
    thermal(m,name('Stiffness'),pos(880,55,110,46,rev),back,k);
else
    blk(m,'Math Operations/Gain',name('Stiffness'),pos(880,55,86,44,rev),back,...
        'Gain',[w '^2' k '2*pi*' w '*wa_splitHz*cos(4*wa_stiffnessAxis)']);
end
coupled=['Coupling_' other '_to_' L];
blk(m,'built-in/Subsystem',coupled,pos(480,430,240,120,rev),side);
crossTerms([m '/' coupled],w,sign,other,forward,returnPort,dynamic);
connect(m,name('Force'),name('ForceSum'),forward);
connect(m,coupled,name('ForceSum'),returnPort);
connect(m,name('ForceSum'),name('StiffnessSum'),returnPort);
connect(m,name('StiffnessSum'),name('DampingSum'),returnPort);
connect(m,name('DampingSum'),name('Velocity'),1);
connect(m,name('Velocity'),name('Displacement'),1);
connect(m,name('Displacement'),name('Stiffness'),1);
connect(m,name('Stiffness'),name('StiffnessSum'),forward);
connect(m,name('Velocity'),name('Damping'),1);
connect(m,name('Damping'),name('DampingSum'),forward);
end

function rect=pos(x,y,w,h,rev)
if rev, x=1600-x; y=860-y; end
rect=[x-w/2 y-h/2 x+w/2 y+h/2];
end

function crossTerms(s,w,sign,other,positionPort,speedPort,dynamic)
% 两支计算刚度和阻尼的非对角元，再加反对称旋转耦合。
% X 轴用正的 Bryan 项，Y 轴用负的 Bryan 项。各系数内部采用同一 SI 单位。
q=lower(other); v=['v' q];
blk(s,'built-in/Inport',q,[35 63 65 77],'right');
blk(s,'built-in/Inport',v,[35 303 65 317],'right');
set_param([s '/' q],'Port',num2str(positionPort));
set_param([s '/' v],'Port',num2str(speedPort));
for j=1:2
    if j==1
        sig=q; rate='Acceleration'; value='wa_acc'; mult='2*wa_bryan';
        coeff='CrossStiffness'; gain=['2*pi*' w '*wa_splitHz*sin(4*wa_stiffnessAxis)'];
    else
        sig=v; rate='Rate'; value='wa_omega'; mult='4*wa_bryan';
        coeff='CrossDamping'; gain='-wa_dgamma*sin(4*wa_dampingAxis)';
    end
    y=70+240*(j-1); mul=['Modulate' sig]; sumName=['Sum' sig]; bryan=['Bryan' sig];
    if dynamic && j==1
        thermal(s,coeff,pos(295,y,110,50,false),'right','');
    else
        blk(s,'Math Operations/Gain',coeff,pos(295,y,110,50,false),'right','Gain',gain);
    end
    source(s,rate,pos(92,y+125,100,34,false),'right',value,dynamic);
    blk(s,'Math Operations/Gain',bryan,pos(295,y+125,105,45,false),'right','Gain',[sign mult]);
    blk(s,'Math Operations/Product',mul,pos(475,y+110,45,60,false),'right','ShowName','off');
    blk(s,'Math Operations/Sum',sumName,pos(615,y,25,25,false),'right','Inputs','|++','IconShape','round','ShowName','off');
    connect(s,sig,coeff,1); connect(s,coeff,sumName,1);
    connect(s,rate,bryan,1); connect(s,bryan,mul,2); connect(s,sig,mul,1);
    connect(s,mul,sumName,2);
end
blk(s,'Math Operations/Sum','AccelerationSum',[730 176 758 204],'right','Inputs','++','IconShape','rectangular','ShowName','off');
connect(s,['Sum' q],'AccelerationSum',1); connect(s,['Sum' v],'AccelerationSum',2);
out(s,'coupling',1,[840 183 870 197],'right','AccelerationSum');
end

function crossWire(m,L,other)
dst=['Coupling_' other '_to_' L];
connect(m,['Displacement' other],dst,1+strcmp(L,'Y'));
connect(m,['Velocity' other],dst,1+strcmp(L,'X'));
end

function blk(s,type,name,rect,direction,varargin)
if ~startsWith(type,'built-in/'), type=['simulink/' type]; end
add_block(type,[s '/' name],'Orientation',direction,'Position',round(rect),varargin{:});
end

function out(m,name,index,rect,direction,source)
blk(m,'built-in/Outport',name,rect,direction,'Port',num2str(index),'PortDimensions','1');
connect(m,source,name,1);
end

function connect(m,src,dst,j)
add_line(m,[src '/1'],[dst '/' num2str(j)],'autorouting','on');
end

function source(m,n,rect,dir,key,dynamic)
% 一个时钟只读取一列曲线，采样轴和数值为查表参数，不占用信号端口。
if ~dynamic
    blk(m,'Sources/Constant',n,rect,dir,'Value',key); return
end
blk(m,'built-in/Subsystem',n,rect,dir);
s=[m '/' n];lookup(s,key(4:end));
out(s,'value',1,[330 103 360 117],'right','Curve');
end

function lookup(s,n)
blk(s,'Sources/Clock','Time',[25 93 60 127],'right');
blk(s,'Lookup Tables/1-D Lookup Table','Curve',[110 80 210 140],'right',...
    'BreakpointsForDimension1',['wa_t_' n],'Table',['wa_u_' n],...
    'InterpMethod','Linear point-slope','ExtrapMethod','Clip');
connect(s,'Time','Curve',1);
end

function thermal(m,n,rect,dir,k)
% 温度先插值后换算角频率，避免对平方刚度插值产生误差。非对角项只含一次频率。
blk(m,'built-in/Subsystem',n,rect,dir);s=[m '/' n];lookup(s,'temp');
blk(s,'Math Operations/Gain','Slope',[260 90 365 130],'right','Gain','2*pi*wa_f0*wa_temperatureCoeff');
blk(s,'Math Operations/Bias','Offset',[425 90 525 130],'right','Bias',...
    '2*pi*(wa_f0+wa_detuningHz-wa_f0*wa_temperatureCoeff*wa_referenceTemperature)');
connect(s,'Curve','Slope',1);connect(s,'Slope','Offset',1);
if isempty(k)
    blk(s,'Math Operations/Gain','Stiffness',[625 90 730 130],'right','Gain','2*pi*wa_splitHz*sin(4*wa_stiffnessAxis)');
    connect(s,'Offset','Stiffness',1);
else
    blk(s,'Math Operations/Bias','Split',[610 160 710 200],'right','Bias',[k '2*pi*wa_splitHz*cos(4*wa_stiffnessAxis)']);
    blk(s,'Math Operations/Product','Stiffness',[790 95 830 155],'right');
    connect(s,'Offset','Split',1);connect(s,'Offset','Stiffness',1);connect(s,'Split','Stiffness',2);
end
blk(s,'built-in/Inport','q',[610 273 640 287],'right','PortDimensions','1');
blk(s,'Math Operations/Product','Force',[920 100 960 160],'right');
connect(s,'Stiffness','Force',1);connect(s,'q','Force',2);
out(s,'force_out',1,[1010 123 1040 137],'right','Force');
end
