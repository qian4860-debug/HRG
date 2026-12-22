function projection88(g,p,mode)
% 第88号。单路ADC和全通之后的标量权重，开窗、选型与积分由外层执行。
% 只在建图时计算系数，求解时逐拍生成正弦、余弦和三个尾迹，不使用查找表。
[~,B,h]=basis88(p,mode);g.input({'clock'});
g.constant('Period',800);g.constant('First',h.start);
g.sum('Delta','+-','clock','First');g.op('Math','Tick',{'Delta','Period'},'Operator','mod');
g.sum('ReferenceTick','++','Tick','First');g.gain('Phase','ReferenceTick',h.step);
g.constant('Lag',h.lag);g.sum('Reference','+-','Phase','Lag');
g.op('Trigonometry','Sin',{'Reference'},'Operator','sin');
g.op('Trigonometry','Cos',{'Reference'},'Operator','cos');g.constant('DC',1);
basis={'Sin','Cos','DC','Electrode','CV','AP','Slope','Curvature'};
for j=1:3
    s=basis{j+3};g.gain([s 'Argument'],'Tick',h.exponents(j));
    g.op('Math',s,{[s 'Argument']},'Operator','exp');
end
g.gain('Elapsed','CVArgument',-1);g.prod('Slope','CV','Elapsed');
g.prod('Curvature','Slope','Elapsed');
sums={'InPhase1','Quadrature1','InPhase2','Quadrature2'};
for j=1:4
    m=6+2*(j>2);terms=cell(1,m);
    for k=1:m
        terms{k}=g.gain([sums{j} basis{k}],basis{k},B(j,k));
    end
    g.sum(sums{j},repmat('+',1,m),terms{:});
end
g.output({'i1','q1','i2','q2'},sums);
end
