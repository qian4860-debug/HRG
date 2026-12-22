function dac85d_gated_graph(g)
% 第85D号槽门控12-bit带通误差反馈快DAC(TDM-SG-DEF12)纯标量原生子图。
% 驱动门关断(gate<0.5)期间冻结二阶带通误差反馈寄存器(H,G)与物理状态，保持6800Hz同相连续。
p=afeConvPara();T=num2str(p.Ts,17);
g.input({'command_V','gate'});
g.op('ZeroOrderHold','Latch',{'command_V'},'SampleTime',T);
g.op('ZeroOrderHold','LatchGate',{'gate'},'SampleTime',T);
g.gain('Q24','Latch',2^24);
g.op('Rounding','Word',{'Q24'},'Operator','round');

g.delay('H',p.Ts);g.delay('G',p.Ts);g.delay('Previous',p.Ts);
g.delay('PrevStatic',p.Ts);g.delay('LastSegment',p.Ts);

g.gain('DoubleH','H',2);
g.gain('Div14','H',2^-14);g.op('Rounding','Asr14',{'Div14'},'Operator','floor');
g.gain('Div20','H',2^-20);g.op('Rounding','Asr20',{'Div20'},'Operator','floor');
g.sum('Requested','++---','Word','DoubleH','Asr14','Asr20','G');

rcg=(p.tauRC/p.Ts)*(1-exp(-p.Ts/p.tauRC));
winv=round(rcg/(1-rcg)*4096)/4096;
wloss=round(rcg*4096)/4096;

g.sum('Step','+-','Requested','Previous');
g.gain('InverseRC','Step',winv);
g.op('Rounding','Predicted',{'InverseRC'},'Operator','floor');
g.sum('Corrected','++','Requested','Predicted');
g.gain('Scale','Corrected',2^-12);
g.op('Bias','HalfLSB',{'Scale'},'Bias','0.5');
g.op('Rounding','Nearest',{'HalfLSB'},'Operator','floor');
g.op('Saturate','Code',{'Nearest'},'LowerLimit','-2048','UpperLimit','2047');
g.gain('Ideal','Code',4096);

g.sum('CodeChange','+-','Ideal','Previous');
g.gain('HoldLoss','CodeChange',wloss);
g.op('Rounding','Loss',{'HoldLoss'},'Operator','floor');
g.sum('PhysicalCode','+-','Ideal','Loss');
g.sum('Error','+-','Requested','PhysicalCode');
g.op('Saturate','Residual',{'Error'},'LowerLimit','-4096','UpperLimit','4096');

g.gain('Q12toVolts','Ideal',2^-24);
g.gain('Fullscale','Code',2^-11);
g.prod('Square','Fullscale','Fullscale');
g.prod('Cubic','Square','Fullscale');
g.gain('INL','Cubic',p.inlLSB*2^-12);
g.sum('Static','++','Q12toVolts','INL');
g.sum('Difference','+-','PrevStatic','Static');
g.gain('RCArea','Difference',rcg);

g.gain('Segments','Code',1/64);
g.op('Rounding','Segment',{'Segments'},'Operator','floor');
g.sum('Crossing','+-','Segment','LastSegment');
g.op('Saturate','Polarity',{'Crossing'},'LowerLimit','-1','UpperLimit','1');
g.gain('MajorGlitch','Polarity',p.majorGlitchV);
g.sum('Physical','+++','Static','RCArea','MajorGlitch');
g.prod('GatedOut','Physical','LatchGate');

g.op('Switch','HoldH',{'Residual','LatchGate','H'},'Threshold','0.5');g.wire('HoldH','H');
g.op('Switch','HoldG',{'H','LatchGate','G'},'Threshold','0.5');g.wire('HoldG','G');
g.op('Switch','HoldPrev',{'PhysicalCode','LatchGate','Previous'},'Threshold','0.5');g.wire('HoldPrev','Previous');
g.op('Switch','HoldStat',{'Static','LatchGate','PrevStatic'},'Threshold','0.5');g.wire('HoldStat','PrevStatic');
g.op('Switch','HoldSeg',{'Segment','LatchGate','LastSegment'},'Threshold','0.5');g.wire('HoldSeg','LastSegment');

g.output({'voltage_V'},{'GatedOut'});
end
