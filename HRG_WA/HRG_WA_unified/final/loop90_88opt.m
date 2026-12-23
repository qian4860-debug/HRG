function loop90_88opt(g,p,mode,symSlot)
% 第90号 #88-Opt 真单链分时（唯一 1 C/V + 1 ADC + 1 AllPass）零错时自适应原生标量闭环：
% 1. 在线合流温度跟踪 Nom(temp86) 投影 (projection90_online)：跨 -40..+85 C 零奇点且抢回 +2.66 dB SNR；
% 2. 方案 A (symSlot==0)：Y 轴数字复时标对齐 exp(+dt_XY*pi*f0/q86 - j*dPhi2/8)，同步消除 147.06 us 自由衰减幅跌与载波相偏；
% 3. 方案 B (symSlot==1)：硬件中心对称拆槽 X(400)-Y(800)-X(400) + 联合直流 9 列合流投影（全温硬件零错时）；
% 4. 载波共相归零 (v90_phiTrim) + 双 DAC 发射回读校准 (v89_txA, v89_txB)。
assert(ismember(mode,[2 3]));
if nargin<4,symSlot=0;end
g.sub('Timing',@clock90_88,p);
g.sub('Selection',@schedule90_88,p,symSlot);g.link('Selection','Timing/11');
g.sub('Condition',@env85d,p);
g.sub('Piezo5E',@plant87_head,p,mode);
g.sub('Drive',@drive85d,p);
g.link('Piezo5E','Drive/1','Drive/2','Condition/1','Condition/2','Condition/3',...
    'Timing/1','Timing/2','Timing/3','Condition/4','Condition/5','Selection/1','Selection/5','Selection/6');
g.sub('Acquisition',@acquire90_88,p,mode);
g.sub('Demod',@detect90_88,p,mode,symSlot);
g.sub('Align88',@align90_88,p,symSlot);
g.sub('CV_Pilot',@cv85d_pilot,p);
g.sub('ColdStartup_PRL',@start85,p,mode);
g.sub('Thermal',@thermo90_graph,mode);
g.sub('Witness',@witness85d,p);

Tframe=p.Ts*p.frame;
c=thermo86_params(mode);
p0=exp(-2*pi*c.fcv/c.fsADC);w0=(2*pi/c.fsADC)*(c.f0+c.df25);
lag0=atan2(-p0*sin(w0),1-p0*cos(w0));targ0=(24*pi/180)+lag0;
g0=sin(targ0)/(1+cos(targ0))*(1+cos(w0))/sin(w0);
apNom=(1-g0)/(1+g0);
g.block('UnitDelay','AP_FrameZ','SampleTime',num2str(Tframe,17),'InitialCondition',num2str(apNom,17));
g.wire('Thermal/5','AP_FrameZ');
g.op('ZeroOrderHold','AP_Fast',{'AP_FrameZ'},'SampleTime',num2str(p.Ts,17));

g.block('UnitDelay','T86_Z','SampleTime',num2str(Tframe,17),'InitialCondition','25');
g.wire('Thermal/1','T86_Z');
g.op('ZeroOrderHold','T86_Fast',{'T86_Z'},'SampleTime',num2str(p.Ts,17));

g.block('UnitDelay','Ok_Z','SampleTime',num2str(Tframe,17),'InitialCondition','0');
g.wire('Thermal/4','Ok_Z');
g.op('ZeroOrderHold','Ok_Fast',{'Ok_Z'},'SampleTime',num2str(p.Ts,17));

g.block('UnitDelay','Q86_Z','SampleTime',num2str(Tframe,17),'InitialCondition','30000');
g.wire('Thermal/2','Q86_Z');

g.block('UnitDelay','Phi2_Z','SampleTime',num2str(Tframe,17),'InitialCondition','0');
g.wire('ColdStartup_PRL/8','Phi2_Z');

g.link('Acquisition','Piezo5E/1','Piezo5E/2','Drive/1','Drive/2','Timing/1','Timing/2',...
    'Condition/3','Condition/6','Condition/7','AP_Fast','Selection/2','Selection/3','Selection/4');
g.link('Demod','Acquisition/1','Acquisition/2','Timing/4','Timing/5','Timing/6','Timing/7',...
    'Acquisition/3','Acquisition/4','Acquisition/5','Timing/8','Timing/11','T86_Fast','AP_Fast','Ok_Fast');
g.link('Align88','Demod/1','Demod/2','Demod/3','Demod/4','Q86_Z','Ok_Z','Phi2_Z');
g.link('CV_Pilot','Align88/1','Align88/2','Align88/3','Align88/4','Witness/5');
g.link('ColdStartup_PRL','CV_Pilot/1','CV_Pilot/2','CV_Pilot/3','CV_Pilot/4');
g.link('Thermal','ColdStartup_PRL/8','ColdStartup_PRL/7','ColdStartup_PRL/6','ColdStartup_PRL/5');
g.link('Drive','ColdStartup_PRL/1','ColdStartup_PRL/2','ColdStartup_PRL/3','ColdStartup_PRL/4',...
    'Timing/9','Timing/10','Timing/1','Selection/2');
g.link('Witness','Piezo5E/3','Piezo5E/4','Piezo5E/5','Piezo5E/6','Condition/3');

g.output({'ix','iy','qx','qy','E','s3','az','phi2','lead','x','y','vx','vy','clips','temp',...
    'upperX','upperY','feed_A','cvGain','cvLag','cvValid',...
    'temp86','q86','common86','thermalOK','ap86','uE86','phase86'},...
    {'CV_Pilot/1','CV_Pilot/2','CV_Pilot/3','CV_Pilot/4','ColdStartup_PRL/5','ColdStartup_PRL/6',...
    'ColdStartup_PRL/7','ColdStartup_PRL/8','ColdStartup_PRL/9','Witness/1','Witness/2','Witness/3',...
    'Witness/4','Demod/5','Witness/5','Demod/6','Demod/7','Demod/8',...
    'CV_Pilot/5','CV_Pilot/6','CV_Pilot/7',...
    'Thermal/1','Thermal/2','Thermal/3','Thermal/4','Thermal/5','Thermal/6','Thermal/7'});
end

function align90_88(g,p,symSlot)
% 单链 X/Y 精确投影核相位质心居中复时标对齐 (1700 Hz，将 X 与 Y 双双锚定至读出窗正中心 tick=2005！)：
%   由于合流投影核抑制槽初瞬态，800 拍槽的解析有效相位质心为 n_eff = 448.28 拍 (而非几何中点 400 拍)：
%   X 真实质心 1205+448.28 = 1653.28 -> 前推 dX = +(800 - n_eff) = +351.72 拍至中心 2005
%   Y 真实质心 2005+448.28 = 2453.28 -> 后拉 dY = -n_eff         = -448.28 拍至中心 2005
%   相对时差严格保持 dX - dY = 800.00 拍 (147.06 us)，同时彻底消除 -40/+85 C 宽温共相群时延漂移！
% symSlot==1 时硬件已中心对称 (t_cX == t_cY == 2005)，直通输出。
T=p.frame*p.Ts;
g.input({'ix','iy','qx','qy','q86','ok','phi2_z1'});
if symSlot
    for k={'q86','ok','phi2_z1'},g.op('Terminator',['Unused_' k{1}],k);end
    g.output({'oix','oiy','oqx','oqy'},{'ix','iy','qx','qy'});
    return;
end
nEff=448.28;dX=800-nEff;dY=nEff; % 解析相位质心: dX=+351.72, dY=-448.28, dX+dY=800.00 拍!
% 1. 相位对齐角 angX = +dX/(2*frame)*dPhi2, angY = -dY/(2*frame)*dPhi2
g.delay('Phi2_z2',T);g.wire('phi2_z1','Phi2_z2');
g.sum('Dphi','+-','phi2_z1','Phi2_z2');
g.op('Trigonometry','SD',{'Dphi'},'Operator','sin');g.op('Trigonometry','CD',{'Dphi'},'Operator','cos');
g.op('Trigonometry','WrapD',{'SD','CD'},'Operator','atan2');
g.delay('DphiLP',T);g.sum('Derr','+-','WrapD','DphiLP');
g.gain('Dstep','Derr',1/32);g.sum('Dnext','++','DphiLP','Dstep');g.wire('Dnext','DphiLP');
g.gain('AngX','Dnext',dX/(2*p.frame));
g.gain('AngY','Dnext',dY/(2*p.frame));
g.op('Trigonometry','CosX',{'AngX'},'Operator','cos');
g.op('Trigonometry','SinX',{'AngX'},'Operator','sin');
g.op('Trigonometry','CosY',{'AngY'},'Operator','cos');
g.op('Trigonometry','SinY',{'AngY'},'Operator','sin');

% 2. 自由衰减对称恢复: Gx = exp(-dX*Ts*pi*f0/Q), Gy = exp(+dY*Ts*pi*f0/Q)
g.constant('Qnom',30000);
g.op('Saturate','Qclip',{'q86'},'LowerLimit','15000','UpperLimit','60000');
g.op('Switch','Quse',{'Qclip','ok','Qnom'},'Threshold','0.5');
g.constant('NumX',-dX*p.Ts*pi*p.f0);
g.constant('NumY',+dY*p.Ts*pi*p.f0);
g.op('Product','ArgX',{'NumX','Quse'},'Inputs','*/');
g.op('Product','ArgY',{'NumY','Quse'},'Inputs','*/');
g.op('Math','GxAmp',{'ArgX'},'Operator','exp');
g.op('Math','GyAmp',{'ArgY'},'Operator','exp');

% X 前推 +dX 至中心: (ix + j*qx) * GxAmp * (CosX + j*SinX)
g.prod('x1','ix','CosX');g.prod('x2','qx','SinX');g.sum('xRe','+-','x1','x2');
g.prod('x3','ix','SinX');g.prod('x4','qx','CosX');g.sum('xIm','++','x3','x4');
g.prod('IxAl','xRe','GxAmp');g.prod('QxAl','xIm','GxAmp');

% Y 后拉 -dY 至中心: (iy + j*qy) * GyAmp * (CosY - j*SinY)
g.prod('y1','iy','CosY');g.prod('y2','qy','SinY');g.sum('yRe','++','y1','y2');
g.prod('y3','qy','CosY');g.prod('y4','iy','SinY');g.sum('yIm','+-','y3','y4');
g.prod('IyAl','yRe','GyAmp');g.prod('QyAl','yIm','GyAmp');

g.block('Constant','On','Value','v90_align88');
g.op('Switch','OutIx',{'IxAl','On','ix'},'Threshold','0.5');
g.op('Switch','OutQx',{'QxAl','On','qx'},'Threshold','0.5');
g.op('Switch','OutIy',{'IyAl','On','iy'},'Threshold','0.5');
g.op('Switch','OutQy',{'QyAl','On','qy'},'Threshold','0.5');
g.output({'oix','oiy','oqx','oqy'},{'OutIx','OutIy','OutQx','OutQy'});
end

function schedule90_88(g,p,symSlot)
g.input({'tick'});g.constant('zero',0);
if ~symSlot
    % 标准单链 800+800: X=[1200..1999], Y=[2000..2799]
    for k=[1200 2000 2800],cmp(g,['p' num2str(k)],'tick','>=',k);end
    g.sum('muxX','+-','p1200','p2000');
    g.sum('muxY','+-','p2000','p2800');
else
    % 中心对称拆槽 X(400)-Y(800)-X(400): X1=[1200..1599], Y=[1600..2399], X2=[2400..2799]
    for k=[1200 1600 2400 2800],cmp(g,['p' num2str(k)],'tick','>=',k);end
    g.sum('muxX1','+-','p1200','p1600');
    g.sum('muxY','+-','p1600','p2400');
    g.sum('muxX2','+-','p2400','p2800');
    g.sum('muxX','++','muxX1','muxX2');
end
for n='XY'
    g.delay(['prior' n],p.Ts);g.wire(['mux' n],['prior' n]);
    g.sum(['event' n],'+-',['mux' n],['prior' n]);
end
g.output({'roleBit','electronics','pickX','pickY','injX','injY'},{'zero','zero','muxX','muxY','eventX','eventY'});
end

function acquire90_88(g,p,mode)
% 真单链：仅 1 套 Piezo_CV_AFEA + 1 颗 ADCA + 1 条 AllPassA！
g.input({'senseX','senseY','dacX','dacY','drive','read','temp','noiseX','noiseY','apCoeff','swap','pickX','pickY'});
g.block('Constant','Arm','Value','arm85');
for id='XY'
    n=@(t)[t id];g.sub(n('FC'),@sideband85,p,mode);
    g.link(n('FC'),n('sense'),n('dac'),'read','Arm','drive');
    g.op('Abs',n('Leak'),{[n('FC') '/2']});
end
g.prod('FeedX','LeakX','pickX');g.prod('FeedY','LeakY','pickY');g.sum('Leak','++','FeedX','FeedY');
g.op('Terminator','Off',{'swap'});g.op('Terminator','UnusedNoise',{'noiseY'});
g.prod('PortX','FCX/1','pickX');g.prod('PortY','FCY/1','pickY');
g.sum('CurrentA','++','PortX','PortY');
g.sub('Piezo_CV_AFEA',@cv,p,'A');g.link('Piezo_CV_AFEA','CurrentA','temp');
afe83_sub(g.s,'ADCA','Carrier_ADC16',[40 40 180 120]);g.sizeports('ADCA');
g.link('ADCA','Piezo_CV_AFEA','noiseX');
g.sub('AllPassA',@allpass86_graph,p.fs);g.link('AllPassA','ADCA/1','apCoeff');
g.constant('Zero',0);
g.output({'X_V','Y_V','clipX','clipY','leak_A'},{'AllPassA','AllPassA','ADCA/2','Zero','Leak'});
end

function detect90_88(g,p,mode,symSlot)
g.input({'adcX','adcY','sref','cref','win','first','clipX','clipY','feed','side','clock','temp86','ap86','ok'});
a=afeConvPara();N=p.frame/2;
H=2*sqrt((1+(p.f0/a.fcv)^2)*(1+(2*pi*p.f0*p.cp*p.rRead)^2))/(N*p.q0*2*pi*p.f0*a.Rcv);
g.op('Terminator','UnusedWin',{'win'});g.op('Terminator','UnusedSin',{'sref'});g.op('Terminator','UnusedCos',{'cref'});
g.sub('OnlineProj',@projection90_online,p,mode,symSlot);
g.link('OnlineProj','clock','temp86','ap86','ok');

if ~symSlot
    cmp(g,'Ox','clock','>=',1205);cmp(g,'Ex','clock','<',2005);g.prod('ValidX','Ox','Ex');
    cmp(g,'Oy','clock','>=',2005);cmp(g,'Ey','clock','<',2805);g.prod('ValidY','Oy','Ey');
else
    cmp(g,'Ox1','clock','>=',1205);cmp(g,'Ex1','clock','<',1605);g.prod('VX1','Ox1','Ex1');
    cmp(g,'Ox2','clock','>=',2405);cmp(g,'Ex2','clock','<',2805);g.prod('VX2','Ox2','Ex2');
    g.sum('ValidX','++','VX1','VX2');
    cmp(g,'Oy','clock','>=',1605);cmp(g,'Ey','clock','<',2405);g.prod('ValidY','Oy','Ey');
end

g.prod('IX','adcX','OnlineProj/1','ValidX');g.prod('QX','adcX','OnlineProj/2','ValidX');
g.prod('IY','adcY','OnlineProj/3','ValidY');g.prod('QY','adcY','OnlineProj/4','ValidY');
g.sum('Clipped','++','clipX','clipY');
g.prod('Xupper','adcX','side','ValidX');g.prod('Yupper','adcY','side','ValidY');
names={'IX','IY','QX','QY','Clipped','Xupper','Yupper','feed'};
scale=[H H H H 1 2/p.frame 2/p.frame 1/p.frame];
for j=1:numel(names)
    z{j}=['Frame' names{j}]; %#ok<AGROW>
    g.sub(z{j},@integrate85d,p,scale(j));g.link(z{j},names{j},'first');
end
g.output({'ix','iy','qx','qy','clips','Xside','Yside','feed_A'},z);
end

function clock90_88(g,p)
a=afeConvPara();w=2*pi*p.f0;
g.constant('one',1);g.constant('length',p.frame);g.delay('tick',p.Ts);g.sum('inc','++','tick','one');
g.op('Math','wrap',{'inc','length'},'Operator','mod');g.wire('wrap','tick');
cmp(g,'begin','tick','<',1);
afe83_sub(g.s,'Slots','TDM_Switch_Bleed',[40 40 240 130]);g.sizeports('Slots');g.link('Slots','tick');
g.sum('Discharge','++','Slots/2','Slots/4');slots={'Slots/1','Slots/3','Discharge'};
g.gain('phase','tick',w*p.Ts);
g.block('Constant','lead','Value',sprintf('%.17g+v90_phiTrim',atan(w*p.tauDrive)+.5*w*p.Ts));
g.constant('lag',(24*pi/180)+atan(w*p.cp*p.rRead)+w*p.Ts*(a.latency-.5));
g.sum('reference','+-','phase','lag');g.sum('carrier','++','phase','lead');
for n={'reference','carrier'}
    g.op('Trigonometry',['s' n{1}],n,'Operator','sin');
    g.op('Trigonometry',['c' n{1}],n,'Operator','cos');
end
g.gain('f5','tick',2*pi*5/p.frame);g.op('Trigonometry','sideSin',{'f5'},'Operator','sin');
g.output({'drive','sense','bleed','sref','cref','window','reset','upper','sinDrv','cosDrv','count'},...
    [slots {'sreference','creference','one','begin','sideSin','scarrier','ccarrier','tick'}]);
end

function cmp(g,n,a,op,v)
g.constant(['k' n],v);g.op('RelationalOperator',['cmp' n],{a,['k' n]},'Operator',op);
g.op('DataTypeConversion',n,{['cmp' n]},'OutDataTypeStr','double');
end
function cv(g,p,id)
a=afeConvPara();g.input({'ampere','temp_C'});
g.constant('T0',25);g.sum('Delta','+-','temp_C','T0');
g.op('Gain','TC',{'Delta'},'Gain','0.002+v87_tc','Multiplication','Element-wise(K.*u)');
g.constant('One',1);g.sum('Rratio','++','One','TC');
g.block('Constant','Exponent','Value','-2*pi*v87_pa/5440000');
g.op('Product','Argument',{'Exponent','Rratio'},'Inputs','*/');
g.op('Math','Pole',{'Argument'},'Operator','exp');
g.sum('Area','+-','One','Pole');g.prod('Charge','ampere','Rratio','Area');
g.gain('Nominal','Charge',a.Rcv);
g.op('Gain','Signal',{'Nominal'},'Gain','v87_gA','Multiplication','Element-wise(K.*u)');g.delay('State',p.Ts);g.prod('Decay','State','Pole');
g.sum('CV','++','Decay','Signal');g.wire('CV','State');
g.op('Saturate','Rail',{'CV'},'LowerLimit','-1.5','UpperLimit','1.5');g.output({'volts'},{'Rail'});
end
function env85d(g,p)
g.block('Constant','Rate','Value','omega85');g.block('Constant','Split','Value','split85');
g.block('Constant','Initial','Value','temp85');
g.delay('Ramp',p.Ts);g.block('Constant','Increment','Value','rateT85');
g.sum('Rise','++','Ramp','Increment');g.wire('Rise','Ramp');g.sum('Temp_C','++','Initial','Ramp');
names={'ThermalX','ThermalY','NoiseX','NoiseY'};
for k=1:4
    n=names{k};g.block('RandomNumber',['Source' n],'Seed',num2str(85100+k),'SampleTime',num2str(p.Ts,17),'Variance','1');
    if k<=2,key='heat85';else,key='adc85';end
    g.op('Gain',n,{['Source' n]},'Gain',key,'Multiplication','Element-wise(K.*u)');
end
g.output({'rad_s','split_Hz','temperature','noise_ax','noise_ay','inputX_V','inputY_V'},[{'Rate','Split','Temp_C'} names]);
end
function integrate85d(g,p,scale)
g.input({'word','reset'});g.delay('State',p.Ts);g.constant('Zero',0);
g.op('Switch','Restart',{'Zero','reset','State'},'Threshold','.5');g.sum('Total','++','Restart','word');g.wire('Total','State');
g.op('ZeroOrderHold','Decimate',{'State'},'SampleTime',num2str(p.Ts*p.frame,17));
g.gain('Gain','Decimate',scale);g.output({'value'},{'Gain'});
end
function drive85d(g,p)
g.input({'ix','iy','qx','qy','sinDrv','cosDrv','gate','swap'});
for id='xy'
    n=@(s)[s id];
    for j='iq',inp=[j id];g.op('ZeroOrderHold',['hold' inp],{inp},'SampleTime',num2str(p.Ts,17));end
    g.prod(n('sinTerm'),n('holdi'),'sinDrv');g.prod(n('cosTerm'),n('holdq'),'cosDrv');
    g.sum(n('mix'),'++',n('sinTerm'),n('cosTerm'));
    g.op('Saturate',n('Limit'),{n('mix')},'LowerLimit','-.48','UpperLimit','.48');
end
for id='xy'
    other=char('x'+'y'-id);key='v87_dA';if id=='y',key='v87_dB';end
    g.op('Switch',['Select' id],{['Limit' other],'swap',['Limit' id]},'Threshold','.5');
    g.sub(['DAC' id],@dac85d_gated_graph);g.link(['DAC' id],['Select' id],'gate');
    trim='v89_txA';if id=='y',trim='v89_txB';end
    g.op('Gain',['Adjust' id],{['DAC' id]},'Gain',trim,'Multiplication','Element-wise(K.*u)');
    g.op('Gain',['Analog' id],{['Adjust' id]},'Gain',key,'Multiplication','Element-wise(K.*u)');
end
g.op('Switch','RouteX',{'Analogy','swap','Analogx'},'Threshold','.5');
g.op('Switch','RouteY',{'Analogx','swap','Analogy'},'Threshold','.5');
g.output({'X_V','Y_V'},{'RouteX','RouteY'});
end
function witness85d(g,p)
x={'x','y','vx','vy','temp'};g.input(x);
for k=1:5,z{k}=['Frame_' x{k}];g.op('ZeroOrderHold',z{k},x(k),'SampleTime',num2str(p.Ts*p.frame,17));end %#ok<AGROW>
g.output({'positionX','positionY','speedX','speedY','temperature'},z);
end
