function compensate92_graph(g)
% 角度输出局部积分，温度项用连续有效门后的实测差分。所有权值为独立标量。
g.input({'az','temp','predict','baseAngle'});
g.constant('Unit',1);g.gain('DoubleAz','az',2);
for key={'Cos','Sin'}
    b=key{1};g.op('Trigonometry',b,{'az'},'Operator',lower(b));
    g.op('Trigonometry',[b '2'],{'DoubleAz'},'Operator',lower(b));
end
g.sum('Rise','+-','predict','temp');g.gain('D','Rise',.5);
g.prod('D2','D','D');g.block('Constant','Pilot_mrad','Value','v92_phase');
g.gain('Phase','Pilot_mrad',5);g.prod('Coupled','Phase','D');
basis={'Unit','Cos','Sin','Cos2','Sin2'};
terms={'Unit','D','D2','Phase','Coupled'};
prev='';
for i=1:5
    for j=1:5
        k=num2str((i-1)*5+j);
        g.prod(['B' k],basis{j},terms{i});
        g.op('Gain',['K' k],{['B' k]},'Gain',['v92_w' k],'Multiplication','Element-wise(K.*u)');
        if isempty(prev),prev='K1';else,g.sum(['S' k],'++',prev,['K' k]);prev=['S' k];end
    end
end
g.gain('Radians',prev,1e-6/1700);g.delay('Prior',1/1700);
g.sum('Accum','++','Prior','Radians');g.wire('Accum','Prior');
g.sum('Corrected','+-','baseAngle','Accum');
g.op('Gain','Scale',{'Corrected'},'Gain','1/v92_scale','Multiplication','Element-wise(K.*u)');
g.output({'angle','correction_urad_s'},{'Scale',prev});
end
