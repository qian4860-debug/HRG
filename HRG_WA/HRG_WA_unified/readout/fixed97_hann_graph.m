function fixed97_hann_graph(g,p)
% #97 主链偶次双音 (h1=6, h2=12 -> 40.8/81.6 kHz) Q19xQ20 定点 Hann^2 解调子图。
% 新增端口 9 (satCount: 帧内全高速拍 Q19/48b/Q23 饱和总次数) 与端口 10 (peakWord: 帧内 Q23 输出最大绝对字)。
[c,t]=fixed97_rom(p);
g.input({'rawA','rawB','tick','reset'});
o=fixed95_math(g);
refs={'C6','S6','C12','S12'};
for k=1:4
    g.op('Lookup_n-D',refs{k},{'tick'},'NumberOfTableDimensions','1',...
        'BreakpointsForDimension1',mat2str(t'),'Table',mat2str(c(:,k)'),...
        'InterpMethod','Flat','ExtrapMethod','Clip');
end

names={'IA1','QA1','IA2','QA2','IB1','QB1','IB2','QB2'};
y=cell(1,8); sats=cell(1,10); peaks=cell(1,8);
for k=1:2
    rawNm=['raw' char(64+k)];
    rSh=o.shift(rawNm,-19);
    g.constant(['Lo19_' num2str(k)],-2^19);
    g.constant(['Hi19_' num2str(k)],2^19-1);
    g.op('RelationalOperator',['U19_' num2str(k)],{rSh,['Lo19_' num2str(k)]},'Operator','<');
    g.op('RelationalOperator',['O19_' num2str(k)],{rSh,['Hi19_' num2str(k)]},'Operator','>');
    g.op('Logic',['S19b_' num2str(k)],{['U19_' num2str(k)],['O19_' num2str(k)]},'Operator','OR','Inputs','2');
    g.op('DataTypeConversion',['S19_' num2str(k)],{['S19b_' num2str(k)]},'OutDataTypeStr','double');
    g.sub(['InSat_' num2str(k)],@sat_accum,p);
    g.link(['InSat_' num2str(k)],['S19_' num2str(k)],'reset');
    sats{8+k}=['InSat_' num2str(k)];
    v=o.clip(rSh,-2^19,2^19-1);
    for j=1:4
        idx=4*(k-1)+j;
        subNm=['Sum_' names{idx}];
        g.sub(subNm,@accumulate97,p);
        g.link(subNm,o.mul(v,refs{j}),'reset');
        y{idx}=[subNm '/1'];
        sats{idx}=[subNm '/2'];
        peaks{idx}=[subNm '/3'];
    end
end
g.sum('SatTotal','++++++++++',sats{:});
g.op('MinMax','PeakWord',peaks,'Function','max','Inputs','8');
g.output([names {'satCount','peakWord'}],[y {'SatTotal','PeakWord'}]);
end

function accumulate97(g,p)
g.input({'word','reset'});
o=fixed95_math(g);
g.delay('State',p.Ts);
last=o.sel('reset',0,'State');
rawTot=o.add(last,'word');
g.constant('Lo48',-2^47); g.constant('Hi48',2^47-1);
g.op('RelationalOperator','U48',{rawTot,'Lo48'},'Operator','<');
g.op('RelationalOperator','O48',{rawTot,'Hi48'},'Operator','>');
g.op('Logic','S48b',{'U48','O48'},'Operator','OR','Inputs','2');
g.op('DataTypeConversion','S48',{'S48b'},'OutDataTypeStr','double');
g.delay('SatState',p.Ts);
satLast=o.sel('reset',0,'SatState');
satTot=o.add(satLast,'S48');
g.wire(satTot,'SatState');

tot=o.clip(rawTot,-2^47,2^47-1);
g.wire(tot,'State');

Tframe=num2str(p.frame*p.Ts,17);
g.op('ZeroOrderHold','Frame',{'State'},'SampleTime',Tframe);
g.op('ZeroOrderHold','SatFrame',{'SatState'},'SampleTime',Tframe);

rawQ=o.div('Frame',150*2^16);
g.constant('Lo24',-2^23); g.constant('Hi24',2^23-1);
g.op('RelationalOperator','U24',{rawQ,'Lo24'},'Operator','<');
g.op('RelationalOperator','O24',{rawQ,'Hi24'},'Operator','>');
g.op('Logic','S24b',{'U24','O24'},'Operator','OR','Inputs','2');
g.op('DataTypeConversion','S24',{'S24b'},'OutDataTypeStr','double');
g.sum('SatAll','++','SatFrame','S24');

q=o.i24(rawQ);
g.op('Abs','PeakAbs',{q});
g.output({'val','sat','peak'},{o.mul(q,2^-23),'SatAll','PeakAbs'});
end

function sat_accum(g,p)
g.input({'flag','reset'});
o=fixed95_math(g);
g.delay('State',p.Ts);
last=o.sel('reset',0,'State');
tot=o.add(last,'flag');
g.wire(tot,'State');
g.op('ZeroOrderHold','Out',{'State'},'SampleTime',num2str(p.frame*p.Ts,17));
g.output({'count'},{'Out'});
end
