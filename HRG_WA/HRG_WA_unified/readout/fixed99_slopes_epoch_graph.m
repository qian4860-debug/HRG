function fixed99_slopes_epoch_graph(g,T)
% #99 高裕度零浮点漂移 48 位整数递推 OLS 斜率 (int32 Q20 ±2048 mrad/s) + Q25 纪元纯标量原生子图。
% 与 readout/fixed99_slopes_epoch.m 逐帧 9 端口比特一致。
if nargin<2, T=1/1700; end
S25=2^25; S20=2^20;
rateFast=1700*1000*12/(136*(136^2-1));
rateSlow=1700*1000*12/(816*(816^2-1));
kFast=round((rateFast/64)*2^22);
kSlow=round((rateSlow/64)*2^26);

g.input({'angle','ready','trusted','calibrated'});
for a={'ready','trusted','calibrated'}
    g.op('DataTypeConversion',[a{1} 'Num'],a,'OutDataTypeStr','double');
end
g.constant('Zero',0); g.constant('One',1); g.constant('Half',0.5);
g.constant('Lo32',-2^31); g.constant('Hi32',2^31-1);
g.constant('Lim48',2^47-1);

g.gain('AngSc','angle',S25);
g.op('Rounding','AngRnd',{'AngSc'},'Operator','round');
g.op('Abs','AbsAngRnd',{'AngRnd'});
g.constant('Lim28',2^27);
g.op('RelationalOperator','SatAngB',{'AbsAngRnd','Lim28'},'Operator','>=');
g.op('DataTypeConversion','SatAng',{'SatAngB'},'OutDataTypeStr','double');
g.op('Saturate','XQ',{'AngRnd'},'LowerLimit','-134217728','UpperLimit','134217727');

% Fast OLS (W=136) -> int32 Q20 mrad/s
g.op('Delay','F_Exp',{'XQ'},'DelayLength','136','InitialCondition','0','SampleTime',num2str(T,17));
g.delay('F_LastSum',T); g.delay('F_LastMom',T);
g.sum('F_Sum','+-+','XQ','F_Exp','F_LastSum');
g.wire('F_Sum','F_LastSum');
g.gain('F_Drop','F_Exp',136);
g.sum('F_Mom','+-+','F_LastSum','F_Drop','F_LastMom');
g.wire('F_Mom','F_LastMom');
g.gain('F_H','F_Sum',135);
g.gain('F_2M','F_Mom',2);
g.sum('F_Wgt2','+-','F_H','F_2M');
g.gain('F_Mul','F_Wgt2',kFast);
g.gain('F_Sh','F_Mul',2^-22);
g.op('Rounding','R80Raw',{'F_Sh'},'Operator','round');

% Slow OLS (W=816) -> int32 Q20 mrad/s
g.op('Delay','S_Exp',{'XQ'},'DelayLength','816','InitialCondition','0','SampleTime',num2str(T,17));
g.delay('S_LastSum',T); g.delay('S_LastMom',T);
g.sum('S_Sum','+-+','XQ','S_Exp','S_LastSum');
g.wire('S_Sum','S_LastSum');
g.gain('S_Drop','S_Exp',816);
g.sum('S_Mom','+-+','S_LastSum','S_Drop','S_LastMom');
g.wire('S_Mom','S_LastMom');
g.gain('S_H','S_Sum',815);
g.gain('S_2M','S_Mom',2);
g.sum('S_Wgt2','+-','S_H','S_2M');
g.gain('S_WgtSh4','S_Wgt2',1/16);
g.op('Rounding','S_WgtR',{'S_WgtSh4'},'Operator','round');
g.gain('S_Mul','S_WgtR',kSlow);
g.gain('S_Sh','S_Mul',2^-22);
g.op('Rounding','R480Raw',{'S_Sh'},'Operator','round');

g.op('Abs','AbsMomS',{'S_Mom'});
g.op('Abs','AbsWgtS',{'S_Wgt2'});
g.op('RelationalOperator','SatMom1',{'AbsMomS','Lim48'},'Operator','>');
g.op('RelationalOperator','SatMom2',{'AbsWgtS','Lim48'},'Operator','>');
g.op('Logic','SatMomB',{'SatMom1','SatMom2'},'Operator','OR','Inputs','2');
g.op('DataTypeConversion','SatMom',{'SatMomB'},'OutDataTypeStr','double');

g.delay('TickZ',T);
g.sum('TickPlus','++','TickZ','One');
g.op('Saturate','TickNow',{'TickPlus'},'LowerLimit','0','UpperLimit','817');
g.wire('TickNow','TickZ');
g.constant('FillF',137); g.constant('FillS',817);
g.op('RelationalOperator','F_Filled',{'TickNow','FillF'},'Operator','>=');
g.op('RelationalOperator','S_Filled',{'TickNow','FillS'},'Operator','>=');

for tag={'R80','R480'}
    tg=tag{1};
    fillBit='F_Filled'; if strcmp(tg,'R480'), fillBit='S_Filled'; end
    g.op('Switch',[tg 'Use'],{[tg 'Raw'],fillBit,'Zero'},'Criteria','u2 ~= 0');
    g.op('RelationalOperator',[tg 'Lo'],{[tg 'Use'],'Lo32'},'Operator','<');
    g.op('RelationalOperator',[tg 'Hi'],{[tg 'Use'],'Hi32'},'Operator','>');
    g.op('Logic',[tg 'Sb'],{[tg 'Lo'],[tg 'Hi']},'Operator','OR','Inputs','2');
    g.op('DataTypeConversion',[tg 'Sat'],{[tg 'Sb']},'OutDataTypeStr','double');
    g.op('Saturate',[tg 'Q'],{[tg 'Use']},'LowerLimit','-2147483648','UpperLimit','2147483647');
    g.op('Abs',['Abs' tg],{[tg 'Q']});
    g.gain(['Pk' tg 'Sc'],['Abs' tg],1/256);
    g.op('Rounding',['Pk' tg],{['Pk' tg 'Sc']},'Operator','round');
    g.gain([tg 'Out'],[tg 'Q'],1/S20);
end

g.sum('DiffFS','+-','R80Q','R480Q');
g.op('Abs','Spread',{'DiffFS'});
g.block('Constant','ZThrQ','Value','round(zThr*1048576)');
g.block('Constant','DThrQ','Value','round(dThr*1048576)');
g.op('RelationalOperator','Agree',{'Spread','ZThrQ'},'Operator','<=');
g.op('RelationalOperator','Strong',{'AbsR480','DThrQ'},'Operator','>');
g.op('RelationalOperator','ReadyB',{'readyNum','Half'},'Operator','>=');
g.op('Logic','RelDir',{'Agree','Strong','ReadyB'},'Operator','AND','Inputs','3');
g.op('Signum','PolSlow',{'R480Q'});
g.op('Switch','LegDir',{'PolSlow','RelDir','Zero'},'Criteria','u2 ~= 0');

for nm={'PrevWarm','RunZ','ValidZ','EpochZ','OriginZ','ElapsedZ'}
    g.delay(nm{1},T);
end
g.op('RelationalOperator','PastWarm',{'PrevWarm','One'},'Operator','==');
g.op('RelationalOperator','Started',{'readyNum','One'},'Operator','==');
g.op('Logic','Warmed',{'PastWarm','Started'},'Operator','OR','Inputs','2');
g.op('Switch','HoldWarm',{'One','Warmed','Zero'},'Criteria','u2 ~= 0');
g.wire('HoldWarm','PrevWarm');

g.op('RelationalOperator','TrB',{'trustedNum','Half'},'Operator','>=');
g.op('RelationalOperator','CalB',{'calibratedNum','Half'},'Operator','>=');
g.op('Logic','Inside',{'TrB','CalB'},'Operator','AND','Inputs','2');
g.sum('RunInc','++','RunZ','One');
g.op('Switch','RunNow',{'RunInc','Inside','Zero'},'Criteria','u2 ~= 0');
g.wire('RunNow','RunZ');

g.block('Constant','WaitC','Value','epochWait');
g.op('RelationalOperator','Filled',{'RunNow','WaitC'},'Operator','>=');
g.op('Logic','AvB',{'Warmed','Filled'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','AvOut',{'AvB'},'OutDataTypeStr','double');

g.op('RelationalOperator','WasOff',{'ValidZ','Zero'},'Operator','==');
g.op('Logic','Begin',{'AvB','WasOff'},'Operator','AND','Inputs','2');
g.op('Switch','HoldValid',{'One','AvB','Zero'},'Criteria','u2 ~= 0');
g.wire('HoldValid','ValidZ');

g.sum('EpochInc','++','EpochZ','One');
g.op('Switch','EpochNow',{'EpochInc','Begin','EpochZ'},'Criteria','u2 ~= 0');
g.wire('EpochNow','EpochZ');

g.op('Switch','OriginNow',{'XQ','Begin','OriginZ'},'Criteria','u2 ~= 0');
g.wire('OriginNow','OriginZ');

g.sum('ElapInc','++','ElapsedZ','One');
g.op('Switch','ElapNow',{'Zero','Begin','ElapInc'},'Criteria','u2 ~= 0');
g.wire('ElapNow','ElapsedZ');

g.sum('RelQ','+-','XQ','OriginNow');
g.op('Switch','AngPubQ',{'RelQ','AvB','Zero'},'Criteria','u2 ~= 0');
g.gain('AngOut','AngPubQ',1/S25);

g.op('Abs','AbsRelQ',{'AngPubQ'});
g.op('Gain','TravelQ',{'ElapNow'},'Gain','round((rateLimit/1700)*33554432)','Multiplication','Element-wise(K.*u)');
g.sum('BdRawQ','+++','AbsRelQ','TravelQ','One');
g.op('Switch','BdPubQ',{'BdRawQ','AvB','Zero'},'Criteria','u2 ~= 0');
g.gain('BoundOut','BdPubQ',1/S25);

g.sum('SatTotal','++++','SatAng','SatMom','R80Sat','R480Sat');
g.op('Abs','AbsXQ',{'XQ'});
g.gain('PkXSc','AbsXQ',1/16); g.op('Rounding','PkX',{'PkXSc'},'Operator','round');
g.gain('PkMomSc','AbsMomS',2^-25); g.op('Rounding','PkMom',{'PkMomSc'},'Operator','round');
g.op('MinMax','PeakWord',{'PkR80','PkR480','PkX','PkMom'},'Function','max','Inputs','4');

g.output({'rate80','rate480','legacyDir','angleValid','epochID','angleOut','boundRad','satCount','peakWord'},...
    {'R80Out','R480Out','LegDir','AvOut','EpochNow','AngOut','BoundOut','SatTotal','PeakWord'});
end
