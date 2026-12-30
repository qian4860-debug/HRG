function build96_nav()
% 复制第 95 号定点整机。保持物理表头、公开资格、时钟及 76 口不变。
root=fileparts(fileparts(mfilename('fullpath')));m='WA96_Nav_N200';
assert(~bdIsLoaded(m));scratch=tempname;mkdir(scratch);f=fullfile(scratch,[m '.slx']);
copyfile(which('WA95_FixedCIC_Nav_N200.slx'),f);load_system(f);guard=onCleanup(@()close_system(m,0));
p=coeff96(3,3);ws=get_param(m,'ModelWorkspace');
for name=fieldnames(p)',assignin(ws,name{1},p.(name{1}));end
base=[m '/Carrier'];thermal([base '/Thermal'],true);thermal([base '/ThermalEQ'],false);
for id='AB'
    g=plant83Graph([base '/Acquisition/ADC' id]);z=plant83Graph([g.s '/Transfer']);
    % 将 10% 五次谐波份额换成两轴反号的非多项式残差。
    z.gain('Argument96','x',3*pi);z.op('Trigonometry','Shape96',{'Argument96'},'Operator','sin');
    z.gain('Sign96','Shape96',1-2*(id=='B'));z.sum('Diff96','+-','Sign96','T5');
    gain(z,'Perturb96','Diff96','a96delta');z.sum('Joint96','++','Spur','Perturb96');
    reroute(z,'Spur','Out',3,'Joint96');z.finish();
    g.sub('ExternalCal',@inverse,id);g.link('ExternalCal','ToVolts');reroute(g,'ToVolts','CIC5',1,'ExternalCal');g.finish();
end
for id='xy'
    g=plant83Graph([base '/Drive/DAC' id]);g.sub('Predistort',@inverse,'D');g.link('Predistort','command_V');
    reroute(g,'command_V','VScale',1,'Predistort');g.finish();
end
set_param(m,'Description','#96 actuator-only thermal transition and independent inverse calibration; original publication gates preserved');
set_param(m,'SimulationCommand','update');save_system(m);clear guard
copyfile(f,fullfile(root,'final',[m '.slx']));delete(f);rmdir(scratch);rehash
end
function thermal(path,ap)
g=plant83Graph(path);
if ap
    key='a96ap';src='TrefAP';good='Settled';
else
    key='a96eq';src='temp86';good='thermalOK';
end
g.sub('Actuator96',@shape96_graph);g.link('Actuator96',src,good);
g.block('Constant','Enable96','Value',key);g.constant('Room96',25);
g.op('MinMax','Select96',{'Enable96',good},'Function','max','Inputs','2');
g.op('Terminator','EndCode96',{'Actuator96/2'});g.op('Terminator','EndAge96',{'Actuator96/3'});
if ap
    g.sum('Adjust96','+-','Actuator96/1',src);gain(g,'Hz96','Adjust96','v91_slopeCal');
    g.sum('Freq96','++','FrefAP','Hz96');
    select(g,'Temp96','Actuator96/1',src);select(g,'Track96','Freq96','FrefAP');
    reroute(g,src,'Coefficient',1,'Temp96');reroute(g,'FrefAP','Coefficient',2,'Track96');
    reroute(g,good,'SafeAP24',2,'Select96');delete_block([g.s '/Room96']);
else
    g.sum('Offset96','+-','Actuator96/1','Room96');select(g,'Temp96','Offset96','DeltaClip');
    reroute(g,'DeltaClip','DeltaUse',1,'Temp96');reroute(g,good,'DeltaUse',2,'Select96');
end
g.finish();
end
function select(g,n,v,u)
g.op('Switch',n,{v,'Enable96',u},'Threshold','.5');
end
function reroute(g,src,b,j,z)
delete_line(g.s,[src '/1'],[b '/' num2str(j)]);g.wire(z,b,j);
end
function inverse(g,id)
g.input({'V'});g.gain('Scaled','V',1+(id=='D'));
g.op('Saturate','X',{'Scaled'},'LowerLimit','-1','UpperLimit','1');
g.prod('X2','X','X');g.gain('Four','X2',4);g.constant('Three',3);g.sum('Core','+-','Four','Three');
g.prod('T3','Core','X');
if id=='D'
    gain(g,'Err','T3','a96pre');
else
    g.constant('Two',2);g.sum('TwiceT2','+-','Four','Two');
    g.prod('P5','TwiceT2','T3');g.sum('T5','+-','P5','X');
    g.prod('P7','TwiceT2','T5');g.sum('T7','+-','P7','T3');
    for k=[1 3 5 7]
        x=['T' num2str(k)];if k==1,x='X';end
        gain(g,['D' num2str(k)],x,sprintf('a96%s%d',id,k));
    end
    g.sum('Err','++++','D1','D3','D5','D7');
end
g.gain('Scale','Err',2^24);g.op('Rounding','Word',{'Scale'},'Operator','round');g.gain('Delta','Word',2^-24);
g.sum('Cal','++','V','Delta');g.output({'Y'},{'Cal'});
end
function gain(g,n,x,k)
g.op('Gain',n,{x},'Gain',k,'Multiplication','Element-wise(K.*u)');
end
