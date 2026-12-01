function timing65_model(project,folder)
% 从第62号原生闭环派生可观测模型。原始、扣除及补偿后速率均来自实际信号，角度查表仅读在线观测。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(folder,'timing65_protocol.json')));tab=jsondecode(fileread(fullfile(folder,'timing65_training.json')));
prior=fullfile(project,'research','matched_direction_windows_20261130');g=jsondecode(fileread(fullfile(prior,'timing62_calibration.json')));
m='hrg_zero_angle_attribution_native';assert(~bdIsLoaded(m),'请保存并关闭同名模型。');
temp=tempname;mkdir(temp);file=fullfile(temp,[m '.slx']);copyfile(fullfile(prior,'hrg_matched_direction_windows_native.slx'),file);
load_system(file);guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
default=configuration(project,s,tab,g,34.21875,.05);assignin(get_param(m,'ModelWorkspace'),'c',default);
p=[m '/Three angle observations/Candidate records/Causal angular rate'];
node(p,'Raw valid sample','Signal Routing/Switch',{'Fields/9','Frame valid/1','Zero/1'},'Criteria','u2 ~= 0');
for j=[240 480]
    tag=sprintf('%d ms',j);coef=sprintf('fliplr(c.fit%d)',j);
    node(p,['Raw FIR ' tag],'Discrete/Discrete FIR Filter',{'Raw valid sample/1'},'Coefficients',coef);
    node(p,['Raw rate ' tag],'Signal Routing/Switch',{['Raw FIR ' tag '/1'],['Ready ' tag '/1'],'Unavailable/1'},'Criteria','u2 ~= 0');
end
node(p,'Removed 480 ms','Math Operations/Sum',{'Raw rate 480 ms/1','Rate 480 ms/1'},'Inputs','+-');
node(p,'Raw removed corrected','Sinks/Scope',{'Raw rate 480 ms/1','Removed 480 ms/1','Rate 480 ms/1'},'NumInputPorts','3', ...
    'Description','480 ms 速率，依次为原始、谐波补偿扣除量和补偿后的速率，单位 mrad/s。');
node(p,'Residual inputs','Signal Routing/Mux',{'Fields/4','Rate 80 ms/1','Flag 80 ms/1','Rate 240 ms/1','Flag 240 ms/1','Rate 480 ms/1','Flag 480 ms/1'},'Inputs','7');
sub=[p '/Measured phase residual'];add_block('built-in/Subsystem',sub,'Description','用测得的四倍角查冻结残余表。越界时方向待定，原数值口独立。');
buildLookup(sub,[p '/Matched direction windows']);connect(p,'Residual inputs/1','Measured phase residual/1');
node(p,'Diagnostic rates','Signal Routing/Mux',{'Raw rate 240 ms/1','Raw rate 480 ms/1','Removed 480 ms/1','Rate 480 ms/1'},'Inputs','4');
node(p,'Save rate diagnostics','Sinks/To Workspace',{'Diagnostic rates/1'},'VariableName','diagnostic65','SaveFormat','Array','MaxDataPoints','inf');
Simulink.BlockDiagram.arrangeSystem(p);
set_param(m,'Description','五电极分时复用零速归因。默认 34.21875°、50 mHz。diagnostic65 看原始与补偿速率，lookup65 看测得相位、支持位及校准后四个方向。');
allBlocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(allBlocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));save_system(m);cases=lookupTest(sub,default,tab);
rows=cell(1,2);angles=[34.21875 55.78125];splits=[.05 0];dt=1/s.frame_rate_Hz;
for j=1:2
    c=configuration(project,s,tab,g,angles(j),splits(j));in=Simulink.SimulationInput(m);in=in.setVariable('c',c,'Workspace',m);
    o=sim(in);f=o.angleCandidates;old=o.causalScore;base=o.direction62;log=o.lookup65;diag=o.diagnostic65;
    good=all(f(:,[5:8 10])==1,2);ok=logical([old(:,[4 6]),base(:,4)]);rates=[old(:,[3 5]),base(:,3)];
    [v,b,h,bias,inside]=timing65_direction(rates,ok,f(:,4),tab,c.dirD,c.dirZ);
    assert(isequaln(v,base(:,1)) && isequal(b,base(:,5:8)) && isequal(h,log(:,4:7)) && isequal(inside,logical(log(:,2))));
    assert(isequal(isfinite(bias),isfinite(log(:,3))) && max(abs(bias(inside)-log(inside,3)))<1e-10);
    rawRates=timing59_rates(f(:,1),f(:,9),good,dt,s.windows_s(:)');
    corrected=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,splits(j));
    cmp=timing59_rates(f(:,1),corrected,good,dt,s.windows_s(:)');
    expect=[rawRates(:,2:3),rawRates(:,3)-cmp(:,3),cmp(:,3)];avail=isfinite(expect);
    assert(isequal(avail,isfinite(diag)) && isequal(ok,isfinite(cmp)));
    delta=max([abs(expect(avail)-diag(avail));abs(rates(ok)-cmp(ok))]);assert(delta<1e-7);
    assert(all(good) && ~any(o.clipTicks) && isequal(o.physicalLevel,[c.inputLevel;c.inputLevel(end)]));
    rows{j}=struct('beta_deg',angles(j),'split_Hz',splits(j),'rep',1,'t',f(:,1),'raw_rad',f(:,9),'az4',f(:,4),'rates',rates, ...
        'diag',diag,'base',b,'lookup',log,'clip_ticks',o.clipTicks,'own_max_delta_mrad_s',delta);
    fprintf('Native angle %.5f, split %.0f mHz, %d frames.\n',angles(j),1000*splits(j),size(f,1));
end
clear guard;copyfile(file,fullfile(folder,[m '.slx']));
fid=fopen(fullfile(folder,'timing65_native.json'),'w','n','UTF-8');assert(fid>=0);
writer=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('revision',s.revision,'fixture_count',cases,'runs',[rows{:}]))); %#ok<NASGU>
end

function c=configuration(project,s,tab,g,beta,split)
% 两份物理矩阵分别来自 0、50 mHz，静止输入在同一轨迹全程选择其中一份。同步切换标定列。
seed=s.paired_seeds(1,:);z=timing65_setup(project,s,beta,0,0,seed);f=timing65_setup(project,s,beta,.05,0,seed);
if split==0,c=z;else,c=f;end
for field={'Ad','Bd','Af','As','pickoff'}
    n=field{1};c.bank.(n)=cat(3,z.(n),f.(n));
end
c.inputLevel=repmat(1+(split~=0),s.frames,1);c.dirD=g.D(:)';c.dirZ=g.Z;
c.phaseRef=tab.ref_rad;c.phaseKnots=tab.knots_rad(:)';c.residualTable=tab.residual_mrad_s(:)';
end

function buildLookup(q,gate)
% 真实初角只用于表头配置。这里仅接受测得的四倍角、三窗速率和三个质量位。
node(q,'Measurements','Ports & Subsystems/In1',{});node(q,'Fields','Signal Routing/Demux',{'Measurements/1'},'Outputs','7');
node(q,'Reference','Sources/Constant',{},'Value','c.phaseRef');
node(q,'Phase difference','Math Operations/Sum',{'Fields/1','Reference/1'},'Inputs','+-');
for tag={'sin','cos'}
    op=tag{1};node(q,op,'Math Operations/Trigonometric Function',{'Phase difference/1'},'Operator',op);
end
node(q,'Phase coordinate','Math Operations/Trigonometric Function',{'sin/1','cos/1'},'Operator','atan2');
node(q,'First knot','Sources/Constant',{},'Value','c.phaseKnots(1)');node(q,'Last knot','Sources/Constant',{},'Value','c.phaseKnots(end)');
node(q,'Above first','Logic and Bit Operations/Relational Operator',{'Phase coordinate/1','First knot/1'},'Operator','>=');
node(q,'Below last','Logic and Bit Operations/Relational Operator',{'Phase coordinate/1','Last knot/1'},'Operator','<=');
node(q,'In domain','Logic and Bit Operations/Logical Operator',{'Above first/1','Below last/1'},'Operator','AND','Inputs','2');
node(q,'Residual table','Lookup Tables/1-D Lookup Table',{'Phase coordinate/1'},'BreakpointsForDimension1','c.phaseKnots', ...
    'Table','c.residualTable','InterpMethod','Linear point-slope','ExtrapMethod','Clip');
node(q,'Unavailable','Sources/Constant',{},'Value','NaN');
node(q,'Residual or unavailable','Signal Routing/Switch',{'Residual table/1','In domain/1','Unavailable/1'},'Criteria','u2 ~= 0');
cols={};
for j=1:3
    r=sprintf('Adjusted %d',j);b=sprintf('Valid %d',j);
    node(q,r,'Math Operations/Sum',{sprintf('Fields/%d',2*j),'Residual table/1'},'Inputs','+-');
    node(q,b,'Logic and Bit Operations/Logical Operator',{sprintf('Fields/%d',2*j+1),'In domain/1'},'Operator','AND','Inputs','2');
    node(q,[b ' double'],'Signal Attributes/Data Type Conversion',{[b '/1']},'OutDataTypeStr','double');
    cols=[cols,{[r '/1'],[b ' double/1']}]; %#ok<AGROW>
end
node(q,'Adjusted fields','Signal Routing/Mux',cols,'Inputs','6');
copy=[q '/Frozen direction gate'];add_block(gate,copy);
% 门判据直接复用第62号原生子系统，避免在两条方向支路上分别维护门限实现。
delete_line(copy,'Record/1','Direction log/1');delete_block([copy '/Direction log']);
node(copy,'Result','Ports & Subsystems/Out1',{'Record/1'});connect(q,'Adjusted fields/1','Frozen direction gate/1');
node(q,'Status','Signal Routing/Demux',{'Frozen direction gate/1'},'Outputs','8');
for j=1:4,node(q,sprintf('Internal %d',j),'Sinks/Terminator',{sprintf('Status/%d',j)});end
node(q,'Domain double','Signal Attributes/Data Type Conversion',{'In domain/1'},'OutDataTypeStr','double');
node(q,'Output','Signal Routing/Mux',{'Phase coordinate/1','Domain double/1','Residual or unavailable/1','Status/5','Status/6','Status/7','Status/8'},'Inputs','7');
node(q,'Export','Sinks/To Workspace',{'Output/1'},'VariableName','lookup65','SaveFormat','Array','MaxDataPoints','inf');
node(q,'Angular residual and direction','Sinks/Scope',{'Residual or unavailable/1','Status/5','Status/6'},'NumInputPorts','3');
Simulink.BlockDiagram.arrangeSystem(copy);Simulink.BlockDiagram.arrangeSystem(q);
end

function count=lookupTest(q,c,tab)
% 从实际原生子系统复制测试件。检验所有节点、节点中间、域外、绕周及撤去有效位。
name='hrg_phase_residual_fixture';assert(~bdIsLoaded(name));new_system(name);guard=onCleanup(@()close_system(name,0)); %#ok<NASGU>
% 参考相位置零便于直接检查端点，另外送入绕周的内点。常数表仍采用训练所得原值。
c.phaseRef=0;tab.ref_rad=0;k=c.phaseKnots(:);mid=(k(1:end-1)+k(2:end))/2;
az=[k;mid;k(1)-1e-4;k(end)+1e-4;mid(1)+2*pi;repmat(mid(end),3,1)];count=numel(az);ok=true(count,3);
for j=1:3,ok(end-3+j,j)=false;end
r=repmat([.03 .025 .022],count,1);
input=[az r(:,1) ok(:,1) r(:,2) ok(:,2) r(:,3) ok(:,3)];t=(0:count-1)';
set_param(name,'Solver','FixedStepDiscrete','FixedStep','1','StopTime',num2str(count-1),'ReturnWorkspaceOutputs','on');
assignin(get_param(name,'ModelWorkspace'),'c',c);
node(name,'Inputs','Ports & Subsystems/In1',{},'PortDimensions','7','SampleTime','1');add_block(q,[name '/DUT']);connect(name,'Inputs/1','DUT/1');
ds=Simulink.SimulationData.Dataset;ds=ds.addElement(timeseries(input,t),'Inputs');si=Simulink.SimulationInput(name);si=si.setExternalInput(ds);
o=sim(si);log=o.lookup65;[~,~,d,b,support]=timing65_direction(r,ok,az,tab,c.dirD,c.dirZ);
assert(isequal(isfinite(log(:,3)),support) && isequal(log(:,4:7),d) && max(abs(log(support,3)-b(support)))<1e-10);
assert(~any(support(numel(k)+numel(mid)+(1:2))) && support(end-3));
end

function node(p,n,lib,inputs,varargin)
add_block(['simulink/' lib],[p '/' n],varargin{:});
for i=1:numel(inputs),connect(p,inputs{i},sprintf('%s/%d',n,i));end
end
function connect(p,a,b)
add_line(p,a,b,'autorouting','on');
end
