function build96_observers()
% 纯标量台架，分别核对热系数整形和后置方向撤销器。
root=fileparts(fileparts(mfilename('fullpath')));
create('WA96_ThermalSlew',@shape96_graph,root);
create('WA96_Publish',@graph,root);
end
function create(m,fn,root)
assert(~bdIsLoaded(m));new_system(m);cl=onCleanup(@()close_system(m,0));ts=num2str(1/1700,17);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',ts,'StopTime','6',...
 'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
 'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
g=plant83Graph(m);fn(g);
ins=find_system(m,'SearchDepth',1,'BlockType','Inport');
for k=1:numel(ins),set_param(ins{k},'SampleTime',ts,'Interpolate','off');end
g.finish();set_param(m,'SimulationCommand','update');save_system(m,fullfile(root,'final',[m '.slx']));rehash
end
function graph(g)
% 170 帧均值，沿用 0.004 mrad/s 启动证据门。连续 34 帧弱支持才撤销。
T=1/1700;g.input({'rate80','original'});g.constant('One',1);g.constant('Zero',0);
g.constant('VetoDepth',34);g.constant('MinSupport',floor(.004*2^22));
g.gain('Scale','rate80',2^22);g.op('Rounding','Nearest',{'Scale'},'Operator','round');
g.op('Saturate','Code',{'Nearest'},'LowerLimit','-8388608','UpperLimit','8388607');
g.op('Delay','Past',{'Code'},'DelayLength','170','InitialCondition','0','SampleTime',num2str(T,17));
g.delay('Acc',T);g.sum('Sum','++-','Acc','Code','Past');g.wire('Sum','Acc');
g.gain('Average','Sum',1/170);g.op('Rounding','Fast',{'Average'},'Operator','round');
g.prod('Projected','Fast','original');
g.op('RelationalOperator','Weak',{'Projected','MinSupport'},'Operator','<=');
g.op('RelationalOperator','Moving',{'original','Zero'},'Operator','~=');
g.op('Logic','CountNow',{'Moving','Weak'},'Inputs','2','Operator','AND');
g.delay('OldCount',T);g.sum('Add','++','OldCount','One');
g.op('Saturate','Clamp',{'Add'},'LowerLimit','0','UpperLimit','34');
g.op('Switch','Run',{'Clamp','CountNow','Zero'},'Criteria','u2 ~= 0');g.wire('Run','OldCount');
g.op('RelationalOperator','Reject',{'Run','VetoDepth'},'Operator','>=');
g.op('Switch','Publish',{'Zero','Reject','original'},'Criteria','u2 ~= 0');
g.op('Abs','Active',{'Publish'});
g.output({'direction','valid','meanQ22','weakCount'},{'Publish','Active','Fast','Run'});
end
