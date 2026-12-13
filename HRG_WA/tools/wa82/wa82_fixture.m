function out=wa82_fixture(name,source,c,values,clock,dt)
% 边界试验沿用原生标量子系统，各列独立注入。NaN 与正负无穷通过专用门注入。
assert(~bdIsLoaded(name));load_system('simulink');new_system(name);
guard=onCleanup(@()close_system(name,0)); %#ok<NASGU>
assignin(get_param(name,'ModelWorkspace'),'c',c);
set_param(name,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(dt,17), ...
    'StopTime',num2str(clock(end),17),'ReturnWorkspaceOutputs','on');
add_block(source,[name '/DUT']);
p=get_param([name '/DUT'],'PortHandles');
assert(numel(p.Inport)==size(values,2),'待测端口和输入通道数不符。');
signals=Simulink.SimulationData.Dataset;
for k=1:size(values,2)
    col=values(:,k);clean=col;clean(~isfinite(col))=0;
    wire=addinput(sprintf('Input %02d',k),clean);
    masks={isnan(col),col==Inf,col==-Inf};tags={'NaN','Inf','-Inf'};
    for j=1:numel(masks)
        if ~any(masks{j}),continue;end
        label=sprintf('Inject %02d %d',k,j);
        active=addinput([label ' enable'],double(masks{j}));
        add_block('simulink/Sources/Constant',[name '/' label ' value'],'Value',tags{j});
        add_block('simulink/Signal Routing/Switch',[name '/' label],'Criteria','u2 ~= 0');
        add_line(name,[label ' value/1'],[label '/1']);
        add_line(name,active,[label '/2']);
        add_line(name,wire,[label '/3']);
        wire=[label '/1'];
    end
    add_line(name,wire,sprintf('DUT/%d',k));
end
in=Simulink.SimulationInput(name);
out=wa82_collect(sim(in.setExternalInput(signals)));
    function port=addinput(tag,x)
        add_block('simulink/Ports & Subsystems/In1',[name '/' tag], ...
            'PortDimensions','1','OutDataTypeStr','double','SampleTime',num2str(dt,17));
        series=timeseries(x,clock);series=setinterpmethod(series,'zoh');
        signals=signals.addElement(series,tag);port=[tag '/1'];
    end
end
