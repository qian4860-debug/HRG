function build92_nav(n,project,ef)
% M2 双链，运行时分别装载工装见证和拟合标量，50/100 mHz 同图同核。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<2,project=fileparts(root);end
if nargin<3,ef=false;end
[p,src,b]=case92(n,50,50);T=1/1700;f=frozen92(n,50);
nav='WA_Guard_Nav86B';
q=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
ref=jsondecode(fileread(fullfile(project,'HRG_WA_unified','tests','fit85.json')));
assert(~bdIsLoaded(nav));load_system(which([nav '.slx']));guard=onCleanup(@()close_system(nav,0));

m=sprintf('WA92_Nav_N%d',n);
if ef,m=sprintf('WA92_NavEF_N%d',n);src=sprintf('WA92_EF_N%d',n);end
assert(~bdIsLoaded(m) && ~bdIsLoaded(src));
load_system(which([src '.slx']));done=onCleanup(@()close_system(src,0));
new_system(m);shut=onCleanup(@()close_system(m,0));g=plant83Graph(m);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),'StopTime','2.2',...
    'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
    'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','第92号双频差标定、热动态与相位补偿，低速方向和资格校验');
ws=get_param(m,'ModelWorkspace');
embed90(g,src,'Carrier');embed90(g,nav,'Guard');
for group={names91(p),coeff90(p,2,'X'),coeff90(p,2,'Y'),fc85_coeffs(p,2),names92(p,b.phase,f,"clean")}
    cfg=group{1};for key=fieldnames(cfg)',assignin(ws,key{1},cfg.(key{1}));end
end
assignin(ws,'preferIQ',0);assignin(ws,'zThr',q.D(2));assignin(ws,'dThr',q.Z(2,1));
assignin(ws,'witnessBudget86',1.3);assignin(ws,'witnessPhaseBudget86',1.3);
assignin(ws,'w3Budget86',1.5);assignin(ws,'freeze86',0);
adapt90([m '/Guard']);patch92_phase([m '/Guard']);g.sizeports('Guard');

b=find_system([m '/Guard'],'Type','Block','SampleTime','1');
for j=1:numel(b),set_param(b{j},'SampleTime',num2str(T,17));end

g.sub('Bridge',@bridge92,f.base,ref(2).fit(5));
g.link('Bridge','Carrier/7','Carrier/6','Carrier/8','Carrier/19','Carrier/15',...
    'Carrier/21','Carrier/22','Carrier/23','Carrier/24','Carrier/25','Carrier/27','Carrier/29');

gLinks={...
    'Bridge/1','Bridge/2','Bridge/3','Bridge/4','Bridge/5','Bridge/6',...
    'Bridge/7','Bridge/8','Bridge/9','Bridge/10','Bridge/11',...
    'Bridge/12','Bridge/13','Bridge/14','Bridge/15','Bridge/16','Bridge/17',...
    'Bridge/21','Bridge/22','Bridge/10','Bridge/23','Bridge/24',...
    'Bridge/25','Bridge/26','Bridge/10','Bridge/27',...
    'Bridge/20'};
g.link('Guard',gLinks{:});

cNames=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86 predC active');
to=arrayfun(@(j)sprintf('Carrier/%d',j),1:30,'UniformOutput',false);
gTargets=[1:12 15 26 27 32 33 37:42];
gNames=strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold');
for j=1:44
    key=sprintf('Guard/%d',j);
    if ismember(j,gTargets),to{end+1}=key; %#ok<AGROW>
    else,g.op('Terminator',['Debug' num2str(j)],{key});end
end
bExtra={'Bridge/18','Bridge/19','Bridge/13','Bridge/12','Bridge/20','Bridge/21','Bridge/25'};
bNames=strsplit('bias probeCode cmValid common domain witnessCV witnessW3');
g.sub('Motion92',@direction92_graph);g.link('Motion92','Guard/4','Guard/5','Guard/2','Guard/7','Guard/27');
g.block('Constant','CenterOffset','Value','v92_center-50');
g.sum('Split_mHz','++','Guard/1','CenterOffset');to{31}='Split_mHz';
gNames{8}='legacyDirValid';gNames{11}='legacyDirection';
more={'reference_mHz','qualified','profileReason','correction','motion','motionValid','slow','localDf'};
out={'Bridge/28','Bridge/29','Bridge/30','Bridge/31','Motion92/1','Motion92/2','Motion92/3','Guard/1'};
g.output([cNames gNames bNames more],[to bExtra out]);

set_param([m '/Carrier'],'Position',[40 60 260 940]);
set_param([m '/Bridge'],'Position',[540 120 770 1040]);
set_param([m '/Guard'],'Position',[1080 40 1340 1280]);
Simulink.BlockDiagram.arrangeSystem(m,'FullLayout','true');
set_param(m,'ZoomFactor','FitSystem');
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
fprintf('Integrated %s.slx\n',m);
clear shut done
end

function bridge92(g,fit,scale)
T=1/1700;
g.input({'az','s3','phase','gain','stimulus_C','pilotOK','temp86','q86','common86','thermalOK','uE86','predC'});
g.sub('Dynamics',@bias91_graph,fit.coeff,fit.gain,fit.r2phi);
g.link('Dynamics','az','s3','phase','temp86','uE86','thermalOK');
g.sub('Joint',@compensate92_graph);g.link('Joint','az','temp86','predC','Dynamics/1');
g.sub('Clocks',@clocks92,T);
g.sub('Transducer',@source90,T);g.link('Transducer','stimulus_C');
g.sub('Witness_CV',@witnessCV90,T);g.link('Witness_CV','gain');
g.sub('Witness_W3',@witnessW3_90,T);g.link('Witness_W3','common86','thermalOK');
g.sub('Probe',@bridge86cm,T,true,'freeze86',0.65);
g.link('Probe','Transducer/1','Witness_CV/1','Clocks/4');

g.gain('S3_sign','s3',-scale);g.gain('Phase_sign','phase',-1);
g.op('Abs','AbsoluteS3',{'s3'});g.block('Constant','Ceiling','Value','v92_limit');
g.op('RelationalOperator','Linear',{'AbsoluteS3','Ceiling'},'Operator','<=');
g.constant('Tmin',-41);g.constant('Tmax',86);
g.op('RelationalOperator','Tlo',{'temp86','Tmin'},'Operator','>=');
g.op('RelationalOperator','Thi',{'temp86','Tmax'},'Operator','<=');
g.constant('Qmin',22000);g.constant('Qmax',34000);
g.op('RelationalOperator','Qlo',{'q86','Qmin'},'Operator','>=');
g.op('RelationalOperator','Qhi',{'q86','Qmax'},'Operator','<=');
g.op('DataTypeConversion','PilotBit',{'pilotOK'},'OutDataTypeStr','boolean');
g.op('DataTypeConversion','ThermBit',{'thermalOK'},'OutDataTypeStr','boolean');
g.sub('Profile',@qual92_graph);
for j=1:10
    src=['Record' num2str(j)];
    g.block('Constant',src,'Value',['v92_c' num2str(j)],'SampleTime',num2str(T,17));
    g.wire(src,'Profile',j);
end
g.constant('LocalCenter',50);g.sum('Off','+-','Clocks/2','LocalCenter');
g.op('Abs','Offset',{'Off'});g.constant('Width',6);
g.op('RelationalOperator','InRange',{'Offset','Width'},'Operator','<=');
g.op('DataTypeConversion','Qualified',{'Profile'},'OutDataTypeStr','boolean');
g.op('Logic','Support',{'Linear','Tlo','Thi','Qlo','Qhi','PilotBit','ThermBit','Qualified','InRange'},'Operator','AND','Inputs','9');
g.op('DataTypeConversion','PassBool',{'Support'},'OutDataTypeStr','boolean');
g.op('DataTypeConversion','CVValidNum',{'PilotBit'},'OutDataTypeStr','double');

g.block('Constant','DeltaBudget','Value','witnessBudget86');
g.block('Constant','PhaseBudget','Value','witnessPhaseBudget86');
g.block('Constant','W3Budget','Value','w3Budget86');

g.output({'az_rad','stokes','phi_rad','df_mHz','valid','raw_rad','strobe','seq','t0','t1','status',...
    'cm_mHz','cm_valid','cm_t1','count','check_mHz','response_mHz','bias','reason','domain',...
    'aux_mHz','aux_valid','budget_mHz','budgetPhase_mHz','w3_mHz','w3_valid','w3_budget_mHz','measured','permit','mask','trim'},...
    {'az','S3_sign','Phase_sign','Clocks/2','Clocks/3','Joint/1','Clocks/4','Clocks/5','Clocks/6','Clocks/1',...
    'Clocks/3','Probe/1','Probe/2','Clocks/1','Probe/3','Probe/4','Probe/5','Dynamics/2','Probe/6','PassBool',...
    'Witness_CV/1','CVValidNum','DeltaBudget','PhaseBudget','Witness_W3/1','Witness_W3/2','W3Budget','Clocks/7','Profile/1','Profile/2','Joint/2'});
end

function source90(g,T)
g.input({'Temp_C'});g.constant('Room',25);g.sum('Delta','+-','Temp_C','Room');
g.gain('Resonance','Delta',-170);g.constant('Nominal',200.00011);g.sum('Signal','++','Nominal','Resonance');
lag(g,'First','Signal',212,T);g.delay('Older',T);g.wire('First','Older');
g.sum('Pair','++','First','Older');g.gain('Centroid','Pair',.5);g.output({'observed_mHz'},{'Centroid'});
end
function witnessCV90(g,T)
g.input({'GainCV'});g.constant('Unity',1);g.sum('Deviation','+-','GainCV','Unity');
k=thermometer86();g.constant('K1',k(1));prev='K1';
for j=2:numel(k)
    v=num2str(j);g.constant(['K' v],k(j));g.prod(['Term' v],prev,'Deviation');
    g.sum(['Value' v],'++',['Term' v],['K' v]);prev=['Value' v];
end
lag(g,'First',prev,204,T);g.delay('Older',T);g.wire('First','Older');
g.sum('Pair','++','First','Older');g.gain('Centroid','Pair',.5);g.output({'thermal_mHz'},{'Centroid'});
end
function witnessW3_90(g,T)
g.input({'common86','thermalOK'});
lag(g,'First','common86',43,T);g.delay('Older',T);g.wire('First','Older');
g.sum('Pair','++','First','Older');g.gain('Centroid','Pair',.5);
lag(g,'OkOld','thermalOK',44,T);
g.constant('Half',0.5);
g.op('RelationalOperator','NowOK',{'thermalOK','Half'},'Operator','>=');
g.op('RelationalOperator','PastOK',{'OkOld','Half'},'Operator','>=');
g.op('Logic','BothOK',{'NowOK','PastOK'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','W3Valid',{'BothOK'},'OutDataTypeStr','double');
g.output({'w3_mHz','w3_valid'},{'Centroid','W3Valid'});
end
function lag(g,n,src,count,T)
g.op('Delay',n,{src},'DelayLength',num2str(count),'InitialCondition','0','SampleTime',num2str(T,17));
end
function clocks92(g,T)
g.block('Constant','One','Value','1','SampleTime',num2str(T,17));
g.delay('Tick',T);g.sum('IncTick','++','Tick','One');g.wire('IncTick','Tick');
g.constant('N',425);g.constant('Offset',212);g.sum('Left','+-','Tick','N');
g.sum('Grid','+-','Tick','Offset');g.op('Math','Remainder',{'Grid','N'},'Operator','mod');
g.constant('First',637);g.constant('Zero',0);
g.op('RelationalOperator','Complete',{'Tick','First'},'Operator','>=');
g.op('RelationalOperator','Aligned',{'Remainder','Zero'},'Operator','==');
g.op('Logic','Header',{'Complete','Aligned'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','Packet',{'Header'},'OutDataTypeStr','double');
g.delay('OldSeq',T);g.sum('Index','++','Packet','OldSeq');g.wire('Index','OldSeq');
g.gain('Phase','Tick',2*pi*1.2*T);
g.op('Trigonometry','Drift',{'Phase'},'Operator','sin');g.gain('Jitter','Drift',.002);
g.block('Constant','Witness','Value','v92_c6');
g.block('Constant','Origin','Value','v92_center-50');
g.constant('LeftFault',1487);g.constant('RightFault',2337);
g.op('RelationalOperator','Started',{'Tick','LeftFault'},'Operator','>=');
g.op('RelationalOperator','Unfinished',{'Tick','RightFault'},'Operator','<');
g.op('Logic','Inject',{'Started','Unfinished'},'Operator','AND','Inputs','2');
g.block('Constant','Jump','Value','v92_fault');
g.op('Switch','Pulse',{'Jump','Inject','Zero'},'Criteria','u2 ~= 0');
g.sum('Physical','+++','Witness','Jitter','Pulse');
g.sum('Reference','+-','Physical','Origin');
g.output({'tick','frequency','valid','packet','sequence','left','physical'},{'Tick','Reference','One','Packet','Index','Left','Physical'});
end
function embed90(g,model,name)
src=get_param(model,'ModelWorkspace');dst=get_param(g.s,'ModelWorkspace');
for v=whos(src)'
    val=getVariable(src,v.name);assert(isscalar(val));
    assert(~hasVariable(dst,v.name) || isequal(getVariable(dst,v.name),val),'静态标量重名 %s',v.name);
    assignin(dst,v.name,val);
end
g.block('SubSystem',name);Simulink.BlockDiagram.copyContentsToSubsystem(model,[g.s '/' name]);g.sizeports(name);
end
function adapt90(s)
qualify85b([s '/Health']);
set_param([s '/Health/limit'],'Value','15000');
for sub={'Common','Bound86B'}
    cBlocks=find_system([s '/' sub{1}],'BlockType','Constant');
    for k=1:numel(cBlocks)
        if strcmp(strtrim(get_param(cBlocks{k},'Value')),'900')
            set_param(cBlocks{k},'Value','15000');
        end
    end
end
for q={'Harmonics','Angle','Harmonics_3'}
    h=get_param([s '/' q{1}],'PortHandles');
    for k=[h.Inport(:);h.Outport(:)]'
        line=get_param(k,'Line');if line~=-1,delete_line(line);end
    end
    delete_block([s '/' q{1}]);
end
for q={'Slopes','Epoch','corrAng'}
    add_line(s,'raw_angle_rad/1',[q{1} '/1'],'autorouting','on');
end
add_block('built-in/Inport',[s '/within_calibration'],'Port','27','PortDimensions','1','Position',[1920 1260 1955 1274]);
add_block('built-in/Logic',[s '/InRange'],'Operator','AND','Inputs','2','Position',[2190 1220 2250 1260]);
add_line(s,'within_calibration/1','InRange/1','autorouting','on');
add_line(s,'Tensor/3','InRange/2','autorouting','on');
for q={'Epoch/4','Direction/3'}
    delete_line(s,'Tensor/3',q{1});add_line(s,'InRange/1',q{1},'autorouting','on');
end
end
