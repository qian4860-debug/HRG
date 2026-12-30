function patch95_pipe(m,basePath)
% 按高速释放相位折算五阶抽取及丢样权重，总延迟保持五个载波采样拍。
% Shared converter patch for B and D.
ws=get_param(m,'ModelWorkspace');a=pipe95(2217);
for key=fieldnames(a)',assignin(ws,key{1},a.(key{1}));end
base=struct('v94_dacFS',16384,'v94_dacPos',8191,'v94_dacNeg',-8192,...
 'v94_dacMode',2,'v94_adcScale',2^19,'v94_adcLim',2^19,'v94_adcInv',2^-19,...
 'adc85',a.p95_noise,'v94_track',1,'v94_pilotAmp',.12);
for key=fieldnames(base)',assignin(ws,key{1},base.(key{1}));end
acq=plant83Graph([basePath '/Acquisition']);
for id='AB'
    name=['ADC' id];g=plant83Graph([acq.s '/' name]);
    delete_line(g.s,'Hold/1','ToLSB/1');delete_line(g.s,'Sample2/1','Sample3/1');
    delete_line(g.s,'Sample5/1','adc_V/1');
    for i=3:5,delete_block([g.s '/Sample' num2str(i)]);end
    g.block('Inport','tick','Port','3','PortDimensions','1');
    g.sub('Transfer',@nonlinear,true);g.link('Transfer','Hold');g.wire('Transfer','ToLSB');
    delete_line(g.s,'ToVolts/1','Sample1/1');
    g.sub('CIC5',@filtergraph);g.link('CIC5','ToVolts','tick');
    g.wire('CIC5','Sample1');g.wire('Sample2','adc_V');g.finish();
    acq.sizeports(name);acq.wire('tick',name,3);
end
acq.finish();
for id='xy'
    g=plant83Graph([basePath '/Drive/DAC' id]);
    g.sub('Residual',@nonlinear,false);g.link('Residual','Volt');
    for t={'ErrRC/2','AtEnd/1','Average/1'}
        delete_line(g.s,'Volt/1',t{1});add_line(g.s,'Residual/1',t{1},'autorouting','off');
    end
    g.finish();
end
end
function nonlinear(g,adc)
% Bound distortion inputs only. Preserve the original unclipped overrange monitor.
g.input({'V'});scale=1;if ~adc,scale=2;end
g.gain('Scaled','V',scale);g.op('Saturate','x',{'Scaled'},'LowerLimit','-1','UpperLimit','1');
g.prod('x2','x','x');g.prod('x3','x2','x');g.gain('Quad','x3',4);g.gain('Triple','x',3);
g.sum('T3','+-','Quad','Triple');
if adc
    % P99 static and AC spur budgets are separate adverse terms.
    gain(g,'INL','T3','p95_inl');
    g.prod('x5','x2','x3');g.gain('P','x5',16);g.gain('M','x3',20);g.gain('L','x',5);
    g.sum('T5','+-+','P','M','L');gain(g,'Spur','T5','p95_spur');
    g.sum('Out','+++','V','INL','Spur');
else
    gain(g,'INL','T3','p95_dac');
    g.delay('Previous',-1);g.wire('x','Previous');g.sum('Step','+-','x','Previous');
    gain(g,'Glitch','Step','p95_glitch');g.sum('Out','+++','V','INL','Glitch');
end
g.output({'Volts'},{'Out'});
end
function filtergraph(g)
g.input({'V','tick'});g.constant('Release',200);g.constant('Zero',0);
g.op('RelationalOperator','Awake',{'tick','Release'},'Operator','>=');
g.op('RelationalOperator','First',{'tick','Release'},'Operator','==');
g.op('Switch','X1',{'V','Awake','Zero'},'Criteria','u2 ~= 0');
g.op('Switch','W1',{'V','First','Zero'},'Criteria','u2 ~= 0');
x=cell(1,5);w=x;
for n=1:5
    j=num2str(n);
    if n>1
        for s='XW'
            g.delay([s j],-1);g.wire([s num2str(n-1)],[s j]);
        end
    end
    x{n}=['Main' j];w{n}=['Lost' j];
    gain(g,x{n},['X' j],['p95_k' j]);gain(g,w{n},['W' j],['p95_w' j]);
end
g.sum('Full','+++++',x{:});g.sum('Mask','+++++',w{:});g.sum('CIC','+-','Full','Mask');
g.delay('z1',-1);g.delay('z2',-1);g.wire('CIC','z1');g.wire('z1','z2');
g.gain('Twice','z1',2);g.sum('Curvature','+-+','CIC','Twice','z2');
gain(g,'Correction','Curvature','p95_c');g.sum('Flat','+-','z1','Correction');
g.output({'Y'},{'Flat'});
end
function gain(g,n,x,k)
g.op('Gain',n,{x},'Gain',k,'Multiplication','Element-wise(K.*u)');
end
