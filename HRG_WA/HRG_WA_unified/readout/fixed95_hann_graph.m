function fixed95_hann_graph(g,p)
% 对两路原始 ADC 电压按 5、9 倍频加权，逐帧锁存八项正交积分。
% ADC Q19 times integer Q20 Hann² coefficients. No floating interpolation.
[c,t]=fixed95_rom(p);
g.input({'rawA','rawB','tick','reset'});o=fixed95_math(g);
refs={'C5','S5','C9','S9'};
for k=1:4
    g.op('Lookup_n-D',refs{k},{'tick'},'NumberOfTableDimensions','1',...
        'BreakpointsForDimension1',mat2str(t'),'Table',mat2str(c(:,k)'),...
        'InterpMethod','Flat','ExtrapMethod','Clip');
end
names={'IA1','QA1','IA2','QA2','IB1','QB1','IB2','QB2'}; y=cell(1,8);
for k=1:2
    v=o.clip(o.shift(['raw' char(64+k)],-19),-2^19,2^19-1);
    for j=1:4
        idx=4*(k-1)+j; y{idx}=['Sum_' names{idx}];
        g.sub(y{idx},@accumulate,p); g.link(y{idx},o.mul(v,refs{j}),'reset');
    end
end
g.output(names,y);
end
function accumulate(g,p)
g.input({'word','reset'});o=fixed95_math(g);
g.delay('State',p.Ts);
last=o.sel('reset',0,'State');
tot=o.clip(o.add(last,'word'),-2^47,2^47-1);g.wire(tot,'State');
g.op('ZeroOrderHold','Frame',{'State'},'SampleTime',num2str(p.frame*p.Ts,17));
q=o.i24(o.div('Frame',150*2^16));
g.output({'val'},{o.mul(q,2^-23)});
end
