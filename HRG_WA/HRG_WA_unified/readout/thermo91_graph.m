function thermo91_graph(g,mode,fs)
% 表头标定与被测件独立，超前只能用已通过热观测门的历史样本。
c=thermo86_params(mode);c.fsADC=fs;
g.input({'phi2','az','s3','E'});
g.sub('Split_projection',@projection,c);g.link('Split_projection','phi2','az','s3');
g.sub('Radial_balance',@radial,c);g.link('Radial_balance','E');
g.sub('Mean_F',@smooth,c);g.link('Mean_F','Split_projection');
g.sub('Mean_U',@smooth,c);g.link('Mean_U','Radial_balance/1');
g.sub('Mean_growth',@smooth,c);g.link('Mean_growth','Radial_balance/2');
g.sub('Dual_inversion',@invert,c);g.link('Dual_inversion','Mean_F','Mean_U','Mean_growth');

g.sub('Settled',@gate,c);g.link('Settled','Radial_balance/3','s3','Split_projection','Dual_inversion/3','Dual_inversion/1');
g.sub('Trend',@lead91);g.link('Trend','Dual_inversion/1','Settled');
g.block('Constant','UseAP','Value','v91_apLead');
g.op('Switch','TrefAP',{'Trend/1','UseAP','Dual_inversion/1'},'Threshold','.5');
g.sum('DT','+-','TrefAP','Dual_inversion/1');
g.op('Gain','DF',{'DT'},'Gain','v91_slopeCal','Multiplication','Element-wise(K.*u)');
g.sum('FrefAP','++','Dual_inversion/2','DF');
g.sub('Coefficient',@design24,c);g.link('Coefficient','TrefAP','FrefAP');
r0=1;p0=exp(-2*pi*c.fcv/c.fsADC/r0);w0=(2*pi/c.fsADC)*(c.f0+c.df25);
lag0=atan2(-p0*sin(w0),1-p0*cos(w0));targ0=(24*pi/180)+lag0;
g0=sin(targ0)/(1+cos(targ0))*(1+cos(w0))/sin(w0);
apNom=(1-g0)/(1+g0);
g.constant('NominalAP24',apNom);
g.op('Switch','SafeAP24',{'Coefficient/1','Settled','NominalAP24'},'Threshold','0.5');
g.gain('Units_mHz','Dual_inversion/2',1000);
g.output({'Temp_C','Q_est','dfCommon_mHz','valid','apCoeff24','UE_s','phase_rad','predicted','predOn'}, ...
    {'Dual_inversion/1','Dual_inversion/3','Units_mHz','Settled','SafeAP24','Mean_U','Coefficient/2','Trend/1','Trend/2'});
end

function projection(g,c)
g.input({'phase','azimuth','S3'});g.constant('One',1);g.constant('TwiceAxis',2*c.axis);
g.delay('Previous',1/c.fs);g.wire('phase','Previous');g.sum('Diff','+-','phase','Previous');
trig(g,'Sine','sin','Diff');trig(g,'Cosine','cos','Diff');
trig(g,'Wrapped','atan2','Sine','Cosine');g.gain('Rate_Hz','Wrapped',c.fs/(4*pi));
g.sum('Delta','+-','azimuth','TwiceAxis');trig(g,'Axis','cos','Delta');g.op('Gain','Projection',{'Axis'},'Gain','v91_splitCal/2','Multiplication','Element-wise(K.*u)');
g.prod('Orth2','S3','S3');g.sum('Linear','+-','One','Orth2');limit(g,'Guard','Linear',.5,inf);
g.op('Sqrt','Den',{'Guard'});ratio(g,'Split','Projection','Den');
g.sum('Corrected','++','Rate_Hz','Split');g.output({'fc_Hz'},{'Corrected'});
end

function radial(g,c)
g.input({'Energy'});g.constant('One',1);g.constant('Nominal',c.nominalLoss);
limit(g,'Nonnegative','Energy',0,inf);g.op('Sqrt','Amplitude',{'Nonnegative'});
g.sum('Error','+-','One','Amplitude');g.gain('AGC','Error',c.agc);g.sum('Restore','++','AGC','Nominal');
limit(g,'Cap','Restore',-c.capture,c.capture);limit(g,'Safe','Amplitude',.5,inf);
ratio(g,'Radial','Cap','Safe');g.op('Math','LogA',{'Safe'},'Operator','log');
g.delay('Previous',1/c.fs);g.wire('LogA','Previous');g.sum('Diff','+-','LogA','Previous');g.gain('Growth','Diff',c.fs);
g.output({'Injection','dLogA','A'},{'Radial','Growth','Amplitude'});
end

function smooth(g,c)
g.input({'X'});x='X';
for j=1:2
    n=@(s)[s num2str(j)];
    g.op('Delay',n('Old'),{x},'DelayLength',num2str(c.N),'InitialCondition','0','SampleTime',num2str(1/c.fs,17));
    g.sum(n('Change'),'+-',x,n('Old'));g.delay(n('Memory'),1/c.fs);
    g.sum(n('Sum'),'++',n('Memory'),n('Change'));g.wire(n('Sum'),n('Memory'));
    x=g.gain(n('Average'),n('Sum'),1/c.N);
end
g.output({'Y'},{x});
end

function invert(g,c)
g.input({'Freq','Injection','Growth'});g.constant('One',1);
g.constant('Nominal',c.df25);g.constant('Reference',25);
g.constant('OmegaHalf',pi*c.f0);g.constant('Extra',c.extraLoss);
g.sum('Loss','+--','Injection','Growth','Extra');limit(g,'Bound','Loss',.1,inf);
ratio(g,'EstimatedQ','OmegaHalf','Bound');
g.gain('Pull','Injection',1/c.radialNom);
g.gain('Offset','Pull',c.pull0-c.pull1*c.df25);g.gain('Scale','Pull',c.pull1);
g.sum('Numerator','+-','Freq','Offset');g.sum('Denominator','++','One','Scale');
ratio(g,'Common','Numerator','Denominator');
g.sum('Shift','+-','Common','Nominal');
% 单表可标定温漂斜率（默认 -0.17 Hz/C），不再硬编码统一出厂值
g.block('Constant','SlopeHzPerC','Value','v91_slopeCal');
ratio(g,'Thermal','Shift','SlopeHzPerC');
g.sum('Estimate','++','Thermal','Reference');g.output({'T','F_Hz','Q'},{'Estimate','Common','EstimatedQ'});
end

function design24(g,c)
g.input({'Temp','F'});g.constant('One',1);g.constant('Target',24*pi/180);
g.constant('Ref',25);g.constant('Carrier',c.f0);g.constant('Decay',-2*pi*c.fcv/c.fsADC);
g.sum('Delta','+-','Temp','Ref');limit(g,'Range','Delta',-75,70);g.gain('Drift','Range',c.rtc);
g.sum('Ratio','++','One','Drift');ratio(g,'Exponent','Decay','Ratio');g.op('Math','Pole',{'Exponent'},'Operator','exp');
g.sum('Freq','++','Carrier','F');g.gain('W','Freq',2*pi/c.fsADC);
trig(g,'S','sin','W');trig(g,'C','cos','W');g.prod('PS','Pole','S');g.prod('PC','Pole','C');
g.gain('Im','PS',-1);g.sum('Re','+-','One','PC');trig(g,'Lag','atan2','Im','Re');g.sum('TargetSum','++','Target','Lag');
trig(g,'St','sin','TargetSum');trig(g,'Ct','cos','TargetSum');g.sum('Base','++','One','Ct');ratio(g,'TanHalf','St','Base');
g.sum('Width','++','One','C');g.prod('Product','TanHalf','Width');ratio(g,'Shape','Product','S');
g.sum('Numerator','+-','One','Shape');g.sum('Denominator','++','One','Shape');ratio(g,'Coeff','Numerator','Denominator');
g.output({'a','phase'},{'Coeff','Lag'});
end

function gate(g,c)
g.input({'A','S3','Freq','Quality','Temp'});g.constant('One',1);g.constant('Zero',0);
g.op('Abs','Ellipticity',{'S3'});g.op('Abs','AbsFreq',{'Freq'});
check(g,'Lower','A','>=',.96);check(g,'Upper','A','<=',1.04);
check(g,'Linear','Ellipticity','<=',.08);check(g,'Band','AbsFreq','<=',15);
g.op('Logic','Ready',{'Lower','Upper','Linear','Band'},'Inputs','4','Operator','AND');
g.delay('Previous',1/c.fs);g.sum('Increment','++','Previous','One');
limit(g,'Ceiling','Increment',0,2*c.N);
g.op('Switch','Run',{'Ceiling','Ready','Zero'},'Criteria','u2 ~= 0');
g.wire('Run','Previous');
check(g,'Filled','Run','>=',2*c.N);check(g,'Qmin','Quality','>=',18000);check(g,'Qmax','Quality','<=',38000);
check(g,'Tmin','Temp','>=',-41);check(g,'Tmax','Temp','<=',86);
g.op('Logic','Valid',{'Filled','Qmin','Qmax','Tmin','Tmax'},'Inputs','5','Operator','AND');
g.op('DataTypeConversion','Flag',{'Valid'},'OutDataTypeStr','double');g.output({'ok'},{'Flag'});
end

function check(g,n,x,op,v)
b=g.constant([n 'Limit'],v);g.op('RelationalOperator',n,{x,b},'Operator',op);
end
function trig(g,n,op,varargin)
g.op('Trigonometry',n,varargin,'Operator',op);
end
function ratio(g,n,x,y)
g.op('Product',n,{x,y},'Inputs','*/');
end
function limit(g,n,x,lo,hi)
g.op('Saturate',n,{x},'LowerLimit',num2str(lo,17),'UpperLimit',num2str(hi,17));
end
