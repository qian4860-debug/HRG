function bridge85d(g,fit,scale)
% 第85D号全温全Q原生标量桥接子图：
% 1. Dynamics 使用 15 项全温(-40..+85 C)全Q(24k..30k)在线可观补偿器 build85d_bias；
% 2. Witness_CV（C/V导频幅比）作第二旁证，Witness_W3（双源内生共模 common86，延迟43帧对齐425帧质心）
%    作正交第三物理域旁证，接入 WA_Guard_Nav86B 三源共同污染防护；
% 3. TQ_Support 门限覆盖全温 [-41,+86] C 与全 Q [22000,34000]，老化工况下恢复连续角度发布！
T=1/1700;
g.input({'az','s3','phase','gain','stimulus_C','pilotOK','temp86','q86','common86','thermalOK','uE86'});
g.sub('Dynamics',@build85d_bias,fit.coeff,fit.gain);
g.link('Dynamics','az','s3','phase','temp86','uE86','thermalOK');
g.sub('Clocks',@clocks85d,T);
g.sub('Transducer',@source85d,T);g.link('Transducer','stimulus_C');
g.sub('Witness_CV',@witnessCV85d,T);g.link('Witness_CV','gain');
g.sub('Witness_W3',@witnessW3_85d,T);g.link('Witness_W3','common86','thermalOK');
g.sub('Probe',@bridge86cm,T,true,'freeze86',0.65);
g.link('Probe','Transducer/1','Witness_CV/1','Clocks/4');

g.gain('S3_sign','s3',-scale);g.gain('Phase_sign','phase',-1);

% 全温全Q认证支持域门：覆盖 T in [-41, +86] C, Q in [22000, 34000], |s3|<=0.025, thermalOK & pilotOK
g.op('Abs','AbsoluteS3',{'s3'});g.constant('Ceiling',0.025);
g.op('RelationalOperator','Linear',{'AbsoluteS3','Ceiling'},'Operator','<=');
g.constant('Tmin',-41);g.constant('Tmax',86);
g.op('RelationalOperator','Tlo',{'temp86','Tmin'},'Operator','>=');
g.op('RelationalOperator','Thi',{'temp86','Tmax'},'Operator','<=');
g.constant('Qmin',22000);g.constant('Qmax',34000);
g.op('RelationalOperator','Qlo',{'q86','Qmin'},'Operator','>=');
g.op('RelationalOperator','Qhi',{'q86','Qmax'},'Operator','<=');
g.op('DataTypeConversion','PilotBit',{'pilotOK'},'OutDataTypeStr','boolean');
g.op('DataTypeConversion','ThermBit',{'thermalOK'},'OutDataTypeStr','boolean');
g.op('Logic','Support',{'Linear','Tlo','Thi','Qlo','Qhi','PilotBit','ThermBit'},'Operator','AND','Inputs','7');
g.op('DataTypeConversion','PassBool',{'Support'},'OutDataTypeStr','boolean');
g.op('DataTypeConversion','CVValidNum',{'PilotBit'},'OutDataTypeStr','double');

% 旁证预算常数（可通过工作区注入未认证负值测试）
g.block('Constant','DeltaBudget','Value','witnessBudget86');
g.block('Constant','PhaseBudget','Value','witnessPhaseBudget86');
g.block('Constant','W3Budget','Value','w3Budget86');

% 26个输出口：1..17(给Guard基本输入) 18(bias) 19(probeCode) 20(domain)
% 21(aux_mHz) 22(aux_valid) 23(budget_mHz) 24(budgetPhase_mHz) 25(w3_mHz) 26(w3_valid) 27(w3_budget_mHz)
g.output({'az_rad','stokes','phi_rad','df_mHz','valid','raw_rad','strobe','seq','t0','t1','status',...
    'cm_mHz','cm_valid','cm_t1','count','check_mHz','response_mHz','bias','reason','domain',...
    'aux_mHz','aux_valid','budget_mHz','budgetPhase_mHz','w3_mHz','w3_valid','w3_budget_mHz'},...
    {'az','S3_sign','Phase_sign','Clocks/2','Clocks/3','Dynamics/1','Clocks/4','Clocks/5','Clocks/6','Clocks/1',...
    'Clocks/3','Probe/1','Probe/2','Clocks/1','Probe/3','Probe/4','Probe/5','Dynamics/2','Probe/6','PassBool',...
    'Witness_CV/1','CVValidNum','DeltaBudget','PhaseBudget','Witness_W3/1','Witness_W3/2','W3Budget'});
end

function source85d(g,T)
g.input({'Temp_C'});g.constant('Room',25);g.sum('Delta','+-','Temp_C','Room');
g.gain('Resonance','Delta',-170);g.constant('Nominal',200.00011);g.sum('Signal','++','Nominal','Resonance');
lag(g,'First','Signal',212,T);g.delay('Older',T);g.wire('First','Older');
g.sum('Pair','++','First','Older');g.gain('Centroid','Pair',.5);g.output({'observed_mHz'},{'Centroid'});
end

function witnessCV85d(g,T)
g.input({'GainCV'});g.constant('Unity',1);g.sum('Deviation','+-','GainCV','Unity');
k=thermometer86();g.constant('K1',k(1));prev='K1';
for j=2:numel(k)
    v=num2str(j);g.constant(['K' v],k(j));g.prod(['Term' v],prev,'Deviation');
    g.sum(['Value' v],'++',['Term' v],['K' v]);prev=['Value' v];
end
lag(g,'First',prev,204,T);g.delay('Older',T);g.wire('First','Older');
g.sum('Pair','++','First','Older');g.gain('Centroid','Pair',.5);g.output({'thermal_mHz'},{'Centroid'});
end

function witnessW3_85d(g,T)
% 正交第三物理域旁证：谐振子双源内生共模频率 common86（已有169帧平滑群延迟），
% 再延迟43/44帧精确对齐425帧区间质心(212.5帧)。valid 需延迟44帧确认全延迟线已稳定。
g.input({'common86','thermalOK'});
lag(g,'First','common86',43,T);g.delay('Older',T);g.wire('First','Older');
g.sum('Pair','++','First','Older');g.gain('Centroid','Pair',.5);
lag(g,'OkOld','thermalOK',44,T);
g.constant('Half',0.5);
g.op('RelationalOperator','NowOK',{'thermalOK','Half'},'Operator','>=');
g.op('RelationalOperator','PastOK',{'OkOld','Half'},'Operator','>=');
g.op('Logic','BothOK',{'NowOK','PastOK'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','W3Valid',{'BothOK'},'OutDataTypeStr','double');
g.output({'w3_mHz','w3_valid'},{'Centroid','W3Valid'});
end

function lag(g,n,src,count,T)
g.op('Delay',n,{src},'DelayLength',num2str(count),'InitialCondition','0','SampleTime',num2str(T,17));
end

function clocks85d(g,T)
g.block('Constant','One','Value','1','SampleTime',num2str(T,17));
g.delay('Tick',T);g.sum('IncTick','++','Tick','One');g.wire('IncTick','Tick');
g.constant('N',425);g.constant('Offset',212);g.sum('Left','+-','Tick','N');
g.sum('Grid','+-','Tick','Offset');g.op('Math','Remainder',{'Grid','N'},'Operator','mod');
g.constant('First',637);g.constant('Zero',0);
g.op('RelationalOperator','Complete',{'Tick','First'},'Operator','>=');
g.op('RelationalOperator','Aligned',{'Remainder','Zero'},'Operator','==');
g.op('Logic','Header',{'Complete','Aligned'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','Packet',{'Header'},'OutDataTypeStr','double');
g.delay('OldSeq',T);g.sum('Index','++','Packet','OldSeq');g.wire('Index','OldSeq');
g.gain('Phase','Tick',2*pi*1.2*T);
g.op('Trigonometry','Drift',{'Phase'},'Operator','sin');g.gain('Jitter','Drift',.002);
g.constant('Nominal',50);g.sum('Reference','++','Nominal','Jitter');
g.output({'tick','frequency','valid','packet','sequence','left'},{'Tick','Reference','One','Packet','Index','Left'});
end
