function plant83_loop(g,p,mode)
% 仅在建图时选择三种物理接法，图中所有端口和连线都是实标量。
% 振荡由表头初态启动。禁止将真值位置或固有频率反馈到控制律。
reuse=double(mode==3);tdm=mode~=1;
g.sub('Timing',@timing,p,tdm);
g.sub('Piezo5E_Plant',@plant83_head,p);
g.constant('Rate_rad_s',p.omega);g.constant('Temp_C',p.tempC);g.constant('Split_Hz',p.splitHz);
g.constant('Shared',reuse);g.constant('NoiseX',p.noiseAccelX);g.constant('NoiseY',p.noiseAccelY);
g.sub('Acquisition',@acquisition,p);
g.link('Acquisition','Piezo5E_Plant/1','Piezo5E_Plant/2');
g.sub('PRL_demod',@baseband,p,tdm);
g.link('PRL_demod','Acquisition/1','Acquisition/2','Timing/5','Timing/6','Timing/4');
g.sub('Energy_Quadrature',@prl,p);
g.link('Energy_Quadrature','PRL_demod/1','PRL_demod/2','PRL_demod/3','PRL_demod/4');
g.sub('Modulate_DAC',@actuate,p,tdm,reuse);
g.link('Modulate_DAC','Energy_Quadrature/1','Energy_Quadrature/2','Energy_Quadrature/3',...
    'Energy_Quadrature/4','Timing/7','Timing/8','Timing/1');
g.link('Piezo5E_Plant','Modulate_DAC/1','Modulate_DAC/2','Rate_rad_s','Split_Hz','Temp_C',...
    'Shared','Timing/1','Timing/2','Timing/3','NoiseX','NoiseY');
g.sub('WaveAngle',@angle);
g.link('WaveAngle','PRL_demod/1','PRL_demod/2','PRL_demod/3','PRL_demod/4');
g.output({'beta_mod_rad','E','Q','adcX_V','adcY_V','clipX','clipY','dacX_V','dacY_V','x','y',...
    'Ix','Iy','Qx','Qy','valid'},...
    {'WaveAngle','Energy_Quadrature/5','Energy_Quadrature/6','Acquisition/1','Acquisition/2',...
    'Acquisition/3','Acquisition/4','Modulate_DAC/1','Modulate_DAC/2','Piezo5E_Plant/3','Piezo5E_Plant/4',...
    'PRL_demod/1','PRL_demod/2','PRL_demod/3','PRL_demod/4','Timing/4'});
for i=5:8,g.op('Terminator',['Monitor' num2str(i)],{['Piezo5E_Plant/' num2str(i)]});end
end

function attach(g,n,kind,varargin)
afe83_sub(g.s,n,kind,[40 40 180 120]);g.sizeports(n);g.link(n,varargin{:});
end

function timing(g,p,tdm)
a=afeConvPara();assert(p.fs==1/a.Ts && a.frame==p.frame && a.R==16);
g.constant('one',1);g.constant('length',p.frame);g.delay('tick',p.Ts);
g.sum('inc','++','tick','one');
g.op('Math','modulo',{'inc','length'},'Operator','mod');g.wire('modulo','tick');
if tdm
    attach(g,'Slots','TDM_Switch_Bleed','tick');
    g.sum('flush','++','Slots/2','Slots/4');
    % ADC 码延迟后才选取完整一周数据。读出头一周用于建立，不送入解调。
    g.constant('lo',a.readEnd-800+a.latency);g.constant('hi',a.readEnd+a.latency);
    g.op('RelationalOperator','start',{'tick','lo'},'Operator','>=');
    g.op('RelationalOperator','stop',{'tick','hi'},'Operator','<');
    g.op('DataTypeConversion','lower',{'start'},'OutDataTypeStr','double');
    g.op('DataTypeConversion','upper',{'stop'},'OutDataTypeStr','double');
    g.prod('valid','lower','upper');
    src={'Slots/1','Slots/3','flush','valid'};
else
    g.gain('zero','tick',0);g.sum('allTicks','++','zero','one');
    src={'allTicks','allTicks','zero','allTicks'};
end
% 预充整帧及 CIC/IIR 建立段，防止部分帧能量误差驱动 DAC 满幅。
g.op('Delay','ready',{'one'},'SampleTime',num2str(p.Ts,17),'DelayLength',num2str(p.frame+128),'InitialCondition','0');
g.prod('driveEnable',src{1},'ready');if ~tdm,src{1}='driveEnable';else,g.op('Terminator','readyMonitor',{'driveEnable'});end
w=2*pi*p.f0;g.gain('phase','tick',w*p.Ts);
g.constant('lead',atan(w*p.tauDrive)+.5*w*p.Ts);
g.constant('lag',atan(p.f0/a.fcv)+atan(w*p.cp*p.rRead)+w*p.Ts*(a.latency-.5));
g.sum('reference','+-','phase','lag');g.sum('carrier','++','phase','lead');
for n={'reference','carrier'}
    g.op('Trigonometry',['s' n{1}],n,'Operator','sin');
    g.op('Trigonometry',['c' n{1}],n,'Operator','cos');
end
g.output({'drive','sense','bleed','validWord','sref','cref','sdrv','cdrv'},...
    [src {'sreference','creference','scarrier','ccarrier'}]);
end

function acquisition(g,p)
g.input({'iX_A','iY_A'});
for id='XY'
    n=@(s)[s id];
    g.gain(n('fromX'),'iX_A',p.(['measuredGain' id 'X']));
    g.gain(n('fromY'),'iY_A',p.(['measuredGain' id 'Y']));
    g.sum(n('current'),'++',n('fromX'),n('fromY'));
    g.constant(n('voltageNoise'),p.(['afeNoise' id]));
    g.constant(n('adc_error_lut_in'),p.(['adcError' id]));
    attach(g,n('CV'),'Piezo_CV_AFE',n('current'),n('voltageNoise'));
    attach(g,n('ADC'),'Carrier_ADC16',n('CV'),n('adc_error_lut_in'));
    g.constant(n('raw_word_replay'),0);g.sum(n('codeV'),'++',n('ADC'),n('raw_word_replay'));
end
g.output({'X_V','Y_V','clipX','clipY'},{'codeVX','codeVY','ADCX/2','ADCY/2'});
end

function baseband(g,p,tdm)
g.input({'adcX','adcY','sinRef','cosRef','enable'});
for id='XY'
    g.prod(['sample' id],['adc' id],'enable');
    for j='IQ'
        if j=='I',ref='sinRef';else,ref='cosRef';end
        name=[j id];g.prod(['mix' name],['sample' id],ref);
        g.sub(['filter' name],@average,p,tdm);g.link(['filter' name],['mix' name]);
    end
end
g.output({'Ix','Iy','Qx','Qy'},{'filterIX','filterIY','filterQX','filterQY'});
end

function average(g,p,tdm)
a=afeConvPara();N=p.frame/a.R;
duty=1-.75*tdm;gain=2*sqrt(1+(p.f0/a.fcv)^2)/(duty*N*p.q0*2*pi*p.f0*a.Rcv);
g.input({'u'});attach(g,'CIC','CIC_Decim','u');attach(g,'IIR','IIR_Biquad','CIC');
g.op('Delay','old',{'IIR'},'DelayLength',num2str(N),'InitialCondition','0');
g.delay('acc',a.R*p.Ts);g.sum('running','++-','acc','IIR','old');g.wire('running','acc');
g.gain('calibrated','acc',gain);g.output({'iq'},{'calibrated'});
end

function prl(g,p)
g.input({'ix','iy','qx','qy'});
for s={'ix','iy','qx','qy'},g.prod([s{1} '2'],s{1},s{1});end
g.sum('energy','++++','ix2','iy2','qx2','qy2');g.constant('target',1);
g.sum('delta','+-','target','energy');g.gain('restore','delta',2*pi*p.energyBW);
g.constant('loss',pi*p.f0/p.Q);g.sum('radial','++','loss','restore');
g.prod('xy','ix','qy');g.prod('yx','iy','qx');g.sum('det','+-','xy','yx');
g.gain('orth','det',2);g.gain('transverse','orth',2*pi*p.quadBW);
a={'ix','iy','qx','qy'};b={'qy','qx','iy','ix'};signs={' +-',' ++',' ++',' +-'};
for k=1:4
    n=@(s)[s a{k}];
    g.prod(n('e'),'radial',a{k});g.prod(n('q'),'transverse',b{k});
    g.sum(n('h'),strtrim(signs{k}),n('e'),n('q'));
end
g.output({'IX','IY','QX','QY','E','Q'},{'hix','hiy','hqx','hqy','energy','orth'});
end

function actuate(g,p,tdm,reuse)
g.input({'ix','iy','qx','qy','sinDrv','cosDrv','gate'});
gain=-2*2*pi*p.f0*p.q0/(p.b*p.driveGain*(1-.75*tdm)*(1+reuse));
for id='xy'
    n=@(s)[s id];
    for j='iq'
        inp=[j id];g.op('ZeroOrderHold',['hold' inp],{inp},'SampleTime',num2str(p.Ts,17));
    end
    g.prod(n('sinTerm'),n('holdi'),'sinDrv');g.prod(n('cosTerm'),n('holdq'),'cosDrv');
    g.sum(n('mix'),'++',n('sinTerm'),n('cosTerm'));
    g.gain(n('scale'),n('mix'),gain);
    g.prod(n('command'),n('scale'),'gate');attach(g,n('DAC'),'FastDAC_DEF12',n('command'));
    g.prod(n('window'),n('DAC'),'gate');
end
g.output({'X_V','Y_V'},{'windowx','windowy'});
end

function angle(g)
% 原始四倍角在观测窗口内供离线解缠、弱观测门判别，禁止角度反馈。
g.input({'ix','iy','qx','qy'});
for s={'ix','iy','qx','qy'},g.prod([s{1} '2'],s{1},s{1});end
g.sum('R','++--','ix2','qx2','iy2','qy2');
g.prod('in','ix','iy');g.prod('quad','qx','qy');g.sum('xy','++','in','quad');g.gain('S','xy',2);
g.op('Trigonometry','atan',{'S','R'},'Operator','atan2');g.gain('physical','atan',.25);
g.output({'beta'},{'physical'});
end
