function fixed98_navcomp_graph(g)
% #98 全定点数字导航补偿与资格校验纯标量原生子图（替代 Bridge/Joint + Bridge/Profile）。
% 零原生 Trigonometry（25 级四象限 CORDIC）、精确 48 位 Q32 弧度整数累加器、Q16/Q24 整数资格门控。
% 14 标量入 -> 6 标量出 (angle, correction_urad_s, qualified, reason, satCount, peakWord)。
T=1/1700;
g.input({'az','temp','predict','baseAngle',...
    'Profile_mHz','Loaded_mHz','Loaded_slope','Forward_mHz','Reverse_mHz',...
    'Simultaneous_mHz','Orthogonal_ratio','Verified_slope','Hold_mHz','Fresh'});
o=fixed95_math(g);

% === Part 1: Q16/Q24 整数资格校验 (Qual98) ===
g.sub('Qual98',@qual98_graph);
g.link('Qual98','Profile_mHz','Loaded_mHz','Loaded_slope','Forward_mHz','Reverse_mHz',...
    'Simultaneous_mHz','Orthogonal_ratio','Verified_slope','Hold_mHz','Fresh');

% === Part 2: 25 项定点角补偿 (CORDIC + Q20/Q16 权值 + Q32 弧度累加) ===
azRaw=o.shift('az',-21); % Q21 rad
g.constant('Lo24',-2^23); g.constant('Hi24',2^23-1);
g.op('RelationalOperator','Uaz',{azRaw,'Lo24'},'Operator','<');
g.op('RelationalOperator','Oaz',{azRaw,'Hi24'},'Operator','>');
g.op('Logic','SazB',{'Uaz','Oaz'},'Operator','OR','Inputs','2');
g.op('DataTypeConversion','SatAz',{'SazB'},'OutDataTypeStr','double');
azQ=o.i24(azRaw);

g.sub('CordicFull',@cordic98_full_graph);
g.link('CordicFull',azQ);
c1='CordicFull/1'; s1='CordicFull/2';
c2=o.sub(o.shift(o.mul(c1,c1),21),2^22);
s2=o.shift(o.mul(s1,c1),21);

tQ=o.i24(o.shift('temp',-16));
pQ=o.i24(o.shift('predict',-16));
dQ=o.shift(o.sub(pQ,tQ),1);
d2Q=o.shift(o.mul(dQ,dQ),16);
g.block('Constant','PhQ16','Value','round(5*v92_phase*65536)');
cpQ=o.shift(o.mul('PhQ16',dQ),16);

g.constant('OneQ22',2^22);
g.constant('OneQ16',2^16);
basis={'OneQ22',c1,s1,c2,s2};
terms={'OneQ16',dQ,d2Q,'PhQ16',cpQ};
prev='';
for i=1:5
    for j=1:5
        k=(i-1)*5+j;
        kn=num2str(k);
        bk=o.shift(o.mul(basis{j},terms{i}),22);
        g.op('Gain',['W' kn],{bk},'Gain',sprintf('round(v92_w%d*65536)',k),'Multiplication','Element-wise(K.*u)');
        tk=o.shift(['W' kn],16);
        if isempty(prev), prev=tk; else, prev=o.add(prev,tk); end
    end
end
accU=prev;
g.op('Abs','AbsAccU',{accU});
g.constant('Lim24',2^23);
g.op('RelationalOperator','SatAccUB',{'AbsAccU','Lim24'},'Operator','>=');
g.op('DataTypeConversion','SatAccU',{'SatAccUB'},'OutDataTypeStr','double');
g.gain('CorrUradS',accU,2^-16);

kRad=round(2^32*(1e-6/1700)*2^16);
incQ32=o.shift(o.mul(accU,kRad),32);
g.delay('PriorQ32',T);
accumQ32=o.add('PriorQ32',incQ32);
g.wire(accumQ32,'PriorQ32');

g.op('Abs','AbsAccum',{accumQ32});
g.constant('Lim48',2^47);
g.op('RelationalOperator','SatAccumB',{'AbsAccum','Lim48'},'Operator','>=');
g.op('DataTypeConversion','SatAccum',{'SatAccumB'},'OutDataTypeStr','double');

baseQ25=o.shift('baseAngle',-25);
corrQ25=o.sub(baseQ25,o.shift(accumQ32,7));
g.op('Gain','DeltaScRaw',{corrQ25},'Gain','round((1/v92_scale - 1)*4194304)','Multiplication','Element-wise(K.*u)');
outQ25=o.add(corrQ25,o.shift('DeltaScRaw',22));
g.op('Abs','AbsOutQ25',{outQ25});
g.constant('Lim28',2^27);
g.op('RelationalOperator','SatOutB',{'AbsOutQ25','Lim28'},'Operator','>=');
g.op('DataTypeConversion','SatOut',{'SatOutB'},'OutDataTypeStr','double');
g.gain('AngleOut',outQ25,2^-25);

g.sum('SatTotal','++++','SatAz','SatAccU','SatAccum','SatOut');
g.op('Abs','PkAz',{azQ});
g.gain('PkAccSc','AbsAccum',2^-16);
g.op('Rounding','PkAcc',{'PkAccSc'},'Operator','round');
g.gain('PkOutSc','AbsOutQ25',1/16);
g.op('Rounding','PkOut',{'PkOutSc'},'Operator','round');
g.op('MinMax','PeakWord',{'PkAz','AbsAccU','PkAcc','PkOut'},'Function','max','Inputs','4');

g.output({'angle','correction_urad_s','qualified','reason','satCount','peakWord'},...
    {'AngleOut','CorrUradS','Qual98/1','Qual98/2','SatTotal','PeakWord'});
end

function cordic98_full_graph(g)
g.input({'azQ21'});
o=fixed95_math(g);
a24=o.mul('azQ21',8);
piQ=round(pi*2^24); hpiQ=round(0.5*pi*2^24);
hi=o.ge(a24,hpiQ+1);
lo=o.ge(-hpiQ-1,a24);
aRed=o.sel(hi,o.sub(a24,piQ),o.sel(lo,o.add(a24,piQ),a24));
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

function qual98_graph(g)
S16=2^16; S24=2^24;
g.input({'Profile_mHz','Loaded_mHz','Loaded_slope','Forward_mHz','Reverse_mHz',...
    'Simultaneous_mHz','Orthogonal_ratio','Verified_slope','Hold_mHz','Fresh'});
o=fixed95_math(g);
nom=o.shift('Profile_mHz',-16);
ld=o.shift('Loaded_mHz',-16);
slp=o.shift('Loaded_slope',-24);
fwd=o.shift('Forward_mHz',-16);
rev=o.shift('Reverse_mHz',-16);
sim=o.shift('Simultaneous_mHz',-16);
lk=o.shift('Orthogonal_ratio',-24);
chk=o.shift('Verified_slope',-24);
hld=o.shift('Hold_mHz',-16);
fr=o.shift('Fresh',0);

g.constant('Zero',0); g.constant('One',1);
cmp('Current',fr,'==','One');
g.constant('Narrow',round(50*S16)); g.constant('Wide',round(100*S16));
cmp('Is50',nom,'==','Narrow'); cmp('Is100',nom,'==','Wide');
logic('Known','OR','Is50','Is100');
diffOK('Tag',ld,nom,round(0.05*S16)); logic('Matched','AND','Known','Tag');
diffOK('Order',fwd,rev,round(0.015*S16));
diffOK('Witness',sim,ld,round(0.01*S16));
band('Leak',lk,0,round(0.001*S24));
diffOK('Slope',slp,chk,round(0.00003*S24));
band('Scope',slp,round(-0.25*S24),round(-0.10*S24));
logic('Thermal','AND','Scope','Slope');
band('Validation',hld,0,round(2.4*S16));
bal=o.shift(o.add(fwd,rev),1);
diffOK('Agreement',bal,ld,round(0.01*S16));

conditions={'Current','Matched','Order','Witness','Leak','Thermal','Validation','Agreement'};
out=cell(1,8);
for k=1:8
    out{k}=['Flag' num2str(k)];
    g.constant(['B' num2str(k)],2^(k-1));
    g.op('Switch',out{k},{'Zero',conditions{k},['B' num2str(k)]},'Criteria','u2 ~= 0');
end
g.sum('FailureMask','++++++++',out{:});
cmp('AllValid','FailureMask','==','Zero');
g.op('DataTypeConversion','Pass',{'AllValid'},'OutDataTypeStr','double');
g.output({'qualified','reason'},{'Pass','FailureMask'});

    function cmp(name,x,operator,y)
        g.op('RelationalOperator',name,{x,y},'Operator',operator);
    end
    function logic(name,operator,x,y)
        g.op('Logic',name,{x,y},'Operator',operator,'Inputs','2');
    end
    function diffOK(name,x,y,v)
        g.sum([name 'Delta'],'+-',x,y);
        g.op('Abs',[name 'Abs'],{[name 'Delta']});
        g.constant([name 'Limit'],v);
        cmp(name,[name 'Abs'],'<=',[name 'Limit']);
    end
    function band(name,x,lo,hi)
        g.constant([name 'Lo'],lo); g.constant([name 'Hi'],hi);
        cmp([name 'Min'],x,'>=',[name 'Lo']); cmp([name 'Max'],x,'<=',[name 'Hi']);
        logic(name,'AND',[name 'Min'],[name 'Max']);
    end
end
