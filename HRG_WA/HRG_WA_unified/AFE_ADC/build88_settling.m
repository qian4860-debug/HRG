function build88_settling()
% 第88号，双链对照与共享C/V。独立标量输入，未选端维持等效负载。
% 运行前 addpath('Parameter','Heading','AFE_ADC')，模型本身不调用脚本。
p=piezoHeadPara(); a=afeConvPara(); T=a.Ts;
assert(p.fs==a.fs && p.fs/p.f0==800 && a.latency==5 && a.frame==3200);
m='WA88_Settling'; assert(~bdIsLoaded(m),'请先保存并关闭该模型');
new_system(m); done=onCleanup(@()close_system(m,0));
set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(T,17),...
    'StopTime',num2str(3199*T,17),'SaveFormat','Dataset','ReturnWorkspaceOutputs','on',...
    'SaveOutput','on','OutputSaveName','yout','SaveTime','off');
g=plant83Graph(m);
g.input({'Ix_A','Iy_A','RonX_ohm','RonY_ohm','CpX_pF','CpY_pF','Qx_pC','Qy_pC','FCV_Hz','Nx_V','Ny_V'});
g.sub('FourSlots',@clock88,a);
g.sub('ReadoutPole',@pole,T); g.link('ReadoutPole','FCV_Hz');
% X在两方案中同时开始，Y的两种读出时刻相差一周，接通电荷单独注入。
for j=1:3
    tag={'PortX','PortYparallel','PortYserial'}; id='xyy'; ax=id(j); axU=upper(ax);
    first={'FourSlots/3','FourSlots/3','FourSlots/4'};
    g.sub(tag{j},@electrode,p);
    g.link(tag{j},['I' ax '_A'],['Ron' axU '_ohm'],['Cp' axU '_pF'],['Q' ax '_pC'],...
        first{j},'ReadoutPole/1','ReadoutPole/2');
end
g.sum('Both','++','FourSlots/1','FourSlots/2');
g.prod('BothX','Both','PortX');g.prod('BothY','Both','PortYparallel');
g.prod('SelectX','FourSlots/1','PortX');g.prod('SelectY','FourSlots/2','PortYserial');
g.sum('Selected','++','SelectX','SelectY');
g.prod('NoiseX','FourSlots/1','Nx_V');g.prod('NoiseY','FourSlots/2','Ny_V');
g.sum('SameNoise','++','NoiseX','NoiseY');
for k=1:3
    names={'DualX','DualY','Single'}; src={'BothX','BothY','Selected'}; noise={'Nx_V','Ny_V','SameNoise'};
    cv=['CV' names{k}]; adc=['ADC' names{k}];
    g.sub(cv,@cvState,a);g.link(cv,src{k},'ReadoutPole/2');
    g.sub(adc,@converter,a);g.link(adc,cv,noise{k});
end
g.sub('NominalProjection',@project,p,a,false);
g.sub('CurvatureProjection',@project,p,a,true);
g.link('CurvatureProjection','ADCSingle/1','FourSlots/5');
g.link('NominalProjection','ADCSingle/1','FourSlots/5');
g.output({'Vx','Vy','Vs','adcX','adcY','adcS','clipX','clipY','clipS','validX','validY','Ihat','Qhat','Iflat','Qflat'},...
    {'CVDualX','CVDualY','CVSingle','ADCDualX/1','ADCDualY/1','ADCSingle/1',...
    'ADCDualX/2','ADCDualY/2','ADCSingle/2','FourSlots/6','FourSlots/7',...
    'NominalProjection/1','NominalProjection/2','CurvatureProjection/1','CurvatureProjection/2'});
ports=find_system(m,'SearchDepth',1,'BlockType','Inport');
for k=1:numel(ports)
    set_param(ports{k},'SampleTime',num2str(T,17),'Interpolate','off');
end
g.finish();set_param(m,'SimulationCommand','update');
save_system(m,fullfile(fileparts(mfilename('fullpath')),[m '.slx']));
end

function clock88(g,a)
g.delay('Phase',a.Ts);g.constant('One',1);g.constant('Length',3200);
g.sum('Next','++','Phase','One');g.op('Math','Wrap',{'Next','Length'},'Operator','mod');
g.wire('Wrap','Phase');
for j=1:3
    n=['Before' num2str(j)];g.constant(['B' num2str(j)],400+800*j);
    comparison(g,n,'Phase','<',['B' num2str(j)]);
end
g.sum('X','+-','Before2','Before1');g.sum('Y','+-','Before3','Before2');
comparison(g,'Xedge','Phase','==','B1');comparison(g,'Yedge','Phase','==','B2');
g.constant('Shift',3200-1200-a.latency);g.constant('Cycle',800);
g.sum('Aligned','++','Phase','Shift');
g.op('Math','Index',{'Aligned','Cycle'},'Operator','mod');
for ax='XY'
    s=ax;
    for k=1:a.latency
        n=[ax num2str(k)];g.delay(n,a.Ts);g.wire(s,n);s=n;
    end
end
g.output({'readX','readY','connectX','connectY','tick','dataX','dataY'},...
    {'X','Y','Xedge','Yedge','Index','X5','Y5'});
end

function comparison(g,n,x,op,y)
g.op('RelationalOperator',[n 'Check'],{x,y},'Operator',op);
g.op('DataTypeConversion',n,{[n 'Check']},'OutDataTypeStr','double');
end

function pole(g,T)
g.input({'fc_Hz'});
g.op('Saturate','Bandwidth',{'fc_Hz'},'LowerLimit','1000','UpperLimit','1e6');
g.gain('Rate','Bandwidth',2*pi);g.gain('Exponent','Rate',-T);
g.op('Math','Memory',{'Exponent'},'Operator','exp');
g.output({'ratePerSec','b'},{'Rate','Memory'});
end

function electrode(g,p)
% 驻留端接，iR在开关接通时跳变 Q/tau。ZOH精确离散串接形成C/V增量输入。
g.input({'I_A','Ron','Cp_pF','Q_pC','edge','rateCV','b'});
g.constant('One',1);g.constant('Rterm',p.rRead);g.constant('T',p.Ts);
g.op('Saturate','Rswitch',{'Ron'},'LowerLimit','0','UpperLimit','1e5');
g.op('Saturate','Cp',{'Cp_pF'},'LowerLimit','100','UpperLimit','5000');
g.sum('R','++','Rterm','Rswitch');g.gain('C','Cp',1e-12);g.prod('Tau','C','R');
g.op('Product','D',{'T','Tau'},'Inputs','*/');g.gain('Exponent','D',-1);
g.op('Math','a',{'Exponent'},'Operator','exp');
g.gain('Charge','Q_pC',1e-12);g.prod('Pulse','Charge','edge');
g.op('Product','Jump',{'Pulse','Tau'},'Inputs','*/');
g.delay('Memory',p.Ts);g.sum('Offset','++-','Memory','Jump','I_A');
g.prod('Residual','Offset','a');g.sum('State','++','I_A','Residual');g.wire('State','Memory');
% k=(a-b)*tau_e/(tau_e-tau_cv)。等极点时取极限，预先屏蔽分母。
g.prod('Ratio','Tau','rateCV');g.sum('Gap','+-','Ratio','One');
g.op('Abs','Distance',{'Gap'});g.constant('Tolerance',1e-8);
comparison(g,'Near','Distance','<','Tolerance');
g.sum('Safe','++','Gap','Near');g.sum('Diff','+-','a','b');
g.op('Product','Unequal',{'Diff','Ratio','Safe'},'Inputs','**/');
g.prod('Limit','T','rateCV','b');
g.op('Switch','Kappa',{'Limit','Near','Unequal'},'Criteria','u2 > Threshold','Threshold','.5');
g.sum('InputGain','+-','One','b');g.prod('Steady','I_A','InputGain');
g.prod('Tail','Offset','Kappa');g.sum('Increment','++','Steady','Tail');
g.output({'driveCV_A'},{'Increment'});
end

function cvState(g,a)
g.input({'delta_A','b'});g.delay('Memory',a.Ts);
g.prod('Tail','Memory','b');g.gain('Drive','delta_A',a.Rcv);
g.sum('Output','++','Tail','Drive');g.wire('Output','Memory');
g.op('Saturate','Rail',{'Output'},'LowerLimit',num2str(-a.rail),'UpperLimit',num2str(a.rail));
g.output({'V'},{'Rail'});
end

function converter(g,a)
afe83_core(g.s,'Carrier_ADC16',a);
end

function project(g,p,a,robust)
% 固定标称极点。一次只积累一个轴，validX或validY的第800拍读结果。
g.input({'adcV','localTick'});g.constant('Zero',0);g.constant('One',1);
comparison(g,'Continuing','localTick','>','Zero');
fe=-p.Ts/((p.rRead+p.rOn)*p.cp);fc=-p.Ts*2*pi*a.fcv;w=2*pi/800;
n=(0:799)';D=[cos(w*n) sin(w*n) ones(800,1) exp(fe*n) exp(fc*n)];
% 固定权重只在建图时求解，图中全部用标量 Gain。
if robust
    % 仅用标称20 kHz，添加关于带宽的一阶和二阶导数基底。
    c=-fc*n;D=[D c.*exp(-c) c.^2.*exp(-c)];
end
B=(D'*D)\eye(size(D,2));
g.gain('Phase','localTick',w);g.gain('PortExp','localTick',fe);g.gain('AFEexp','localTick',fc);
g.op('Trigonometry','Co',{'Phase'},'Operator','cos');g.op('Trigonometry','Si',{'Phase'},'Operator','sin');
g.op('Math','PortTail',{'PortExp'},'Operator','exp');g.op('Math','CVTail',{'AFEexp'},'Operator','exp');
basis={'Co','Si','One','PortTail','CVTail'};
if robust
    g.gain('Elapsed','AFEexp',-1);
    g.prod('Slope','Elapsed','CVTail');g.prod('Curvature','Elapsed','Slope');
    basis=[basis {'Slope','Curvature'}];
end
for j=1:2
    ids='IQ'; t=ids(j); terms=cell(size(basis));
    for k=1:numel(basis)
        terms{k}=g.gain([t num2str(k)],basis{k},B(j,k));
    end
    g.sum([t 'Weight'],repmat('+',1,numel(basis)),terms{:});g.prod([t 'Sample'],[t 'Weight'],'adcV');
    g.delay([t 'Old'],a.Ts);g.prod([t 'Past'],[t 'Old'],'Continuing');
    g.sum([t 'Sum'],'++',[t 'Past'],[t 'Sample']);g.wire([t 'Sum'],[t 'Old']);
end
g.output({'cosCoeff','sinCoeff'},{'ISum','QSum'});
end
