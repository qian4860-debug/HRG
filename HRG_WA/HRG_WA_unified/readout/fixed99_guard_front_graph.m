function fixed99_guard_front_graph(g,T)
% #99 Guard 全定点纯前馈前端纯标量原生子图（替代 Guard/S3_sensor + Phase_425，彻底清零 Guard 全部 8 颗原生 Trigonometry）。
% 3 标量入 (az4, s3, phi2) -> 6 标量出 (res, slope, cos4, w_mHz, satCount, peakWord)，与 fixed99_guard_front.m 逐拍零差。
if nargin<2, T=1/1700; end
g.input({'az4','s3','phi2'});
o=fixed95_math(g);
g.constant('Lo24',-2^23); g.constant('Hi24',2^23-1);
g.constant('Lo32',-2^31); g.constant('Hi32',2^31-1);

% 1) Q20 az4 -> 模 2*pi 折叠 -> 25 级 CORDIC
azRaw=o.shift('az4',-20);
g.op('RelationalOperator','Uaz',{azRaw,'Lo24'},'Operator','<');
g.op('RelationalOperator','Oaz',{azRaw,'Hi24'},'Operator','>');
g.op('Logic','SazB',{'Uaz','Oaz'},'Operator','OR','Inputs','2');
g.op('DataTypeConversion','SatAz',{'SazB'},'OutDataTypeStr','double');
azQ=o.i24(azRaw);

g.sub('CordicMod',@cordic99_mod2pi_graph);
g.link('CordicMod',azQ);
c1='CordicMod/1'; s1='CordicMod/2';
c2=o.sub(o.shift(o.mul(c1,c1),21),2^22);
s2=o.shift(o.mul(s1,c1),21);

% 2) S3_sensor (Q29 res, Q34 slope)
s3Raw=o.shift('s3',-29);
[s3Q,satS3,pkS3]=sat32('S3',s3Raw);
g.block('Constant','WN1','Value','round(wNom_1*536870912)');
g.op('Gain','WN2',{c1},'Gain','round(wNom_2*536870912)','Multiplication','Element-wise(K.*u)');
g.op('Gain','WN3',{s1},'Gain','round(wNom_3*536870912)','Multiplication','Element-wise(K.*u)');
g.op('Gain','WN4',{c2},'Gain','round(wNom_4*536870912)','Multiplication','Element-wise(K.*u)');
g.op('Gain','WN5',{s2},'Gain','round(wNom_5*536870912)','Multiplication','Element-wise(K.*u)');
g.sum('NomQ','+++++','WN1',o.shift('WN2',22),o.shift('WN3',22),o.shift('WN4',22),o.shift('WN5',22));
g.sum('ResQ','+-',s3Q,'NomQ');
g.gain('ResOut','ResQ',2^-29);

g.block('Constant','WS1','Value','round(wSlp_1*17179869184)');
g.op('Gain','WS2',{c1},'Gain','round(wSlp_2*17179869184)','Multiplication','Element-wise(K.*u)');
g.op('Gain','WS3',{s1},'Gain','round(wSlp_3*17179869184)','Multiplication','Element-wise(K.*u)');
g.op('Gain','WS4',{c2},'Gain','round(wSlp_4*17179869184)','Multiplication','Element-wise(K.*u)');
g.op('Gain','WS5',{s2},'Gain','round(wSlp_5*17179869184)','Multiplication','Element-wise(K.*u)');
g.sum('SlpQ','+++++','WS1',o.shift('WS2',22),o.shift('WS3',22),o.shift('WS4',22),o.shift('WS5',22));
g.gain('SlpOut','SlpQ',2^-34);

% 3) Phase_425 (cos4 恒等式 + Q20 无分支主值卷绕 + 425 帧零漂移整数滑窗)
g.op('Gain','CosAxC1',{c1},'Gain','round(cos(axis4)*4194304)','Multiplication','Element-wise(K.*u)');
g.op('Gain','SinAxS1',{s1},'Gain','round(sin(axis4)*4194304)','Multiplication','Element-wise(K.*u)');
cos4Q=o.shift(o.add('CosAxC1','SinAxS1'),22);
g.gain('Cos4Out',cos4Q,2^-22);

phiRaw=o.shift('phi2',-20);
[phiQ,satPhi,pkPhi]=sat32('Phi',phiRaw);
g.delay('PrevPhi',T); g.wire(phiQ,'PrevPhi');
g.sum('DPhiRaw','+-',phiQ,'PrevPhi');
twoPi20=round(2*pi*2^20);
g.gain('WrDiv','DPhiRaw',1/twoPi20);
g.op('Rounding','WrK',{'WrDiv'},'Operator','round');
g.gain('WrMul','WrK',twoPi20);
g.sum('StepQ','+-','DPhiRaw','WrMul');

g.op('Delay','ExpStep',{'StepQ'},'DelayLength','425','InitialCondition','0','SampleTime',num2str(T,17));
g.delay('PrevWin',T);
g.sum('WinQ','+-+','StepQ','ExpStep','PrevWin');
g.wire('WinQ','PrevWin');

g.gain('WinSh4','WinQ',1/16);
g.op('Rounding','WinR',{'WinSh4'},'Operator','round');
kMHzQ16=round((1700e3/(2*pi*425))*2^16);
g.gain('WMul','WinR',kMHzQ16);
g.gain('WSh16','WMul',2^-16);
g.op('Rounding','WQ16Raw',{'WSh16'},'Operator','round');

g.op('Abs','AbsWinQ',{'WinQ'});
g.op('Abs','AbsWQ',{'WQ16Raw'});
g.constant('Lim32Abs',2^31);
g.op('RelationalOperator','SatW1',{'AbsWinQ','Lim32Abs'},'Operator','>=');
g.op('RelationalOperator','SatW2',{'AbsWQ','Lim32Abs'},'Operator','>=');
g.op('Logic','SatWB',{'SatW1','SatW2'},'Operator','OR','Inputs','2');
g.op('DataTypeConversion','SatW',{'SatWB'},'OutDataTypeStr','double');
g.op('Saturate','WQ16',{'WQ16Raw'},'LowerLimit','-2147483648','UpperLimit','2147483647');
g.gain('WOut','WQ16',2^-16);
g.op('Abs','AbsWOut',{'WQ16'});
g.gain('PkWSc','AbsWOut',1/256); g.op('Rounding','PkW',{'PkWSc'},'Operator','round');

g.sum('SatTotal','++++','SatAz',satS3,satPhi,'SatW');
g.op('Abs','PkAz',{azQ});
g.op('MinMax','PeakWord',{'PkAz',pkS3,pkPhi,'PkW'},'Function','max','Inputs','4');

g.output({'res','slope','cos4','w_mHz','satCount','peakWord'},...
    {'ResOut','SlpOut','Cos4Out','WOut','SatTotal','PeakWord'});

    function [qSig,satSig,pkSig]=sat32(tg,rawSig)
        g.op('RelationalOperator',[tg 'Lo'],{rawSig,'Lo32'},'Operator','<');
        g.op('RelationalOperator',[tg 'Hi'],{rawSig,'Hi32'},'Operator','>');
        g.op('Logic',[tg 'Sb'],{[tg 'Lo'],[tg 'Hi']},'Operator','OR','Inputs','2');
        satSig=[tg 'Sat'];
        g.op('DataTypeConversion',satSig,{[tg 'Sb']},'OutDataTypeStr','double');
        qSig=[tg 'Q'];
        g.op('Saturate',qSig,{rawSig},'LowerLimit','-2147483648','UpperLimit','2147483647');
        g.op('Abs',['Abs' tg],{qSig});
        g.gain(['Pk' tg 'Sc'],['Abs' tg],1/256);
        pkSig=['Pk' tg];
        g.op('Rounding',pkSig,{['Pk' tg 'Sc']},'Operator','round');
    end
end

function cordic99_mod2pi_graph(g)
g.input({'azQ20'});
o=fixed95_math(g);
a24=o.mul('azQ20',16);
twoPiQ=round(2*pi*2^24);
piQ=round(pi*2^24); hpiQ=round(0.5*pi*2^24);
g.gain('WrDiv',a24,1/twoPiQ);
g.op('Rounding','WrK',{'WrDiv'},'Operator','round');
g.gain('WrMul','WrK',twoPiQ);
aWr=o.sub(a24,'WrMul');
hi=o.ge(aWr,hpiQ+1);
lo=o.ge(-hpiQ-1,aWr);
aRed=o.sel(hi,o.sub(aWr,piQ),o.sel(lo,o.add(aWr,piQ),aWr));
flip=o.sel(hi,-1,o.sel(lo,-1,1));
x=g.constant('C0',round(2^29/prod(sqrt(1+2.^(-2*(0:24))))));
y=g.constant('S0',0);
a=aRed;
for k=0:24
    d=o.sel(o.ge(a,0),1,-1);
    u=o.sub(x,o.mul(d,o.shift(y,k)));
    y=o.add(y,o.mul(d,o.shift(x,k)));
    x=u;
    a=o.sub(a,o.mul(d,round(atan(2^-k)*2^24)));
end
c=o.mul(flip,o.shift(x,7));
s=o.mul(flip,o.shift(y,7));
g.output({'CosQ22','SinQ22'},{c,s});
end
