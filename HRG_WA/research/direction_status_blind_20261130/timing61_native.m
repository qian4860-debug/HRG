function report=timing61_native(project,folder)
% 原生图同时输出完整长窗数值和三态方向，与使用同一条件的硬拒发门对拍。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
here=fileparts(mfilename('fullpath'));s=jsondecode(fileread(fullfile(here,'timing61_protocol.json')));
cal=jsondecode(fileread(fullfile(here,'timing61_calibration.json')));L=cal.limits_mrad_s(:)';
m='hrg_direction_status_native';assert(~bdIsLoaded(m),'请先保存并关闭已打开的同名模型。');
source=fullfile(project,'research','dual_window_blind_20261129','hrg_dual_window_blind_native.slx');
tmp=tempname;mkdir(tmp);file=fullfile(tmp,[m '.slx']);copyfile(source,file);load_system(file);
guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
c=timing61_physics(project,s,s.holdout.angles_deg(1),[0 8],'holdout');
c.directionD=L(1);c.directionZ=L(2);[c,~]=configure(c,s,5);
assignin(get_param(m,'ModelWorkspace'),'c',c);
set_param([m '/Four electrode groups and COM/Applied level'],'InputPortWidth','numel(c.inputLevel)');
base=[m '/Three angle observations/Candidate records/Causal angular rate'];gate=[base '/Direction status'];
add_block('built-in/Subsystem',gate,'Description','数值有效位与方向确认位独立。方向 -1、0、+1 对应负向、待确认、正向。');
buildStatus(gate);wire(base,'Gate inputs/1','Direction status/1');Simulink.BlockDiagram.arrangeSystem(base);
set_param(m,'Description','第61号。默认 ±0.01 mrad/s 留出轨迹；方向门使用专用静止标定阈值，待确认时保留有效长窗值。');
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));
save_system(m);fixtures=directed(gate,c,L);rows={};
for k=[5 3]
    [run,meta]=configure(c,s,k);in=Simulink.SimulationInput(m);in=in.setVariable('c',run,'Workspace',m);
    o=sim(in);f=o.angleCandidates;record=o.direction61;windows=o.causalScore;old=o.release60;
    pair=windows(:,[3 5]);ready=logical(windows(:,[4 6]));[v,d,num,known]=timing61_release(pair,ready,L);
    assert(isequal(size(record),[s.holdout.frames 6]));
    assert(isequaln(record,[v(:,4) num(:,4) d(:,4) known(:,4) v(:,3) num(:,3)]));
    measured=[logical(old(:,6)),logical(old(:,8)),logical(record(:,6)),logical(record(:,2))];
    claims=[measured(:,1)&pair(:,2)~=0,measured(:,2)&pair(:,2)~=0,logical(record(:,4)),logical(record(:,4))];
    assert(isequal(measured,num) && isequal(claims,known));
    idx=o.physicalLevel;assert(isequal(idx,[run.inputLevel;run.inputLevel(end)]));grid=run.rateGrid_urad_s(:);
    rows{end+1}=struct('seq',k,'beta_deg',s.holdout.angles_deg(1),'offset_16',[0 8],'family',meta.family, ...
        't',f(:,1),'rate_pair',pair,'physical_urad_s',grid(idx(1:end-1)),'clip_ticks',o.clipTicks, ...
        'tag_value',record(:,1),'tag_direction',record(:,3),'numeric_bits',double(measured)*[1;2;4;8], ...
        'direction_bits',double(claims)*[1;2;4;8]); %#ok<AGROW>
    fprintf('Native %s: %d frames, %d direction confirmations.\n',meta.family,size(f,1),nnz(claims(:,4)));
end
report=struct('revision',s.revision,'limits_mrad_s',L,'fixture_cases',fixtures,'runs',[rows{:}]);clear guard
copyfile(file,fullfile(folder,[m '.slx']));fid=fopen(fullfile(folder,'timing61_native.json'),'w','n','UTF-8');assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));
end

function [cfg,meta]=configure(cfg,s,k)
[idx,meta]=timing61_schedule(s,k,cfg.rateGrid_urad_s);cfg.inputLevel=idx;cfg.p.noise_seed=meta.seeds(1);cfg.p.adc_dither_seeds=meta.seeds(2:3)';
end

function buildStatus(g)
% 候选帧输入为短窗值/有效、长窗值/有效。阈值 Z 严格大于，阈值 D 包含等号。
blk(g,'Measurements','Ports & Subsystems/In1');blk(g,'Fields','Signal Routing/Demux','Outputs','4');wire(g,'Measurements/1','Fields/1');
blk(g,'Finite bound','Sources/Constant','Value','realmax');blk(g,'Not available','Sources/Constant','Value','NaN');
blk(g,'Pending','Sources/Constant','Value','0');blk(g,'D','Sources/Constant','Value','c.directionD');blk(g,'Z','Sources/Constant','Value','c.directionZ');
names={'Short','Long'};
for j=1:2
    tag=names{j};val=sprintf('Fields/%d',2*j-1);flag=sprintf('Fields/%d',2*j);
    unary(g,[tag ' magnitude'],'Math Operations/Abs',val);
    nodes(g,[tag ' finite'],'Logic and Bit Operations/Relational Operator',{[tag ' magnitude/1'],'Finite bound/1'},'Operator','<=');
    nodes(g,[tag ' valid'],'Logic and Bit Operations/Logical Operator',{[tag ' finite/1'],flag},'Operator','AND','Inputs','2');
end
nodes(g,'Difference','Math Operations/Sum',{'Fields/1','Fields/3'},'Inputs','+-');
unary(g,'Difference magnitude','Math Operations/Abs','Difference/1');
nodes(g,'Difference passes','Logic and Bit Operations/Relational Operator',{'Difference magnitude/1','D/1'},'Operator','<=');
nodes(g,'Long exceeds zero band','Logic and Bit Operations/Relational Operator',{'Long magnitude/1','Z/1'},'Operator','>');
nodes(g,'Direction confirmed','Logic and Bit Operations/Logical Operator',{'Short valid/1','Long valid/1','Difference passes/1','Long exceeds zero band/1'},'Operator','AND','Inputs','4');
unary(g,'Sign of long rate','Math Operations/Sign','Fields/3');
nodes(g,'Tagged value','Signal Routing/Switch',{'Fields/3','Long valid/1','Not available/1'},'Criteria','u2 ~= 0');
nodes(g,'Direction or pending','Signal Routing/Switch',{'Sign of long rate/1','Direction confirmed/1','Pending/1'},'Criteria','u2 ~= 0');
nodes(g,'Hard value','Signal Routing/Switch',{'Fields/3','Direction confirmed/1','Not available/1'},'Criteria','u2 ~= 0');
unary(g,'Value flag','Signal Attributes/Data Type Conversion','Long valid/1','OutDataTypeStr','double');
unary(g,'Direction flag','Signal Attributes/Data Type Conversion','Direction confirmed/1','OutDataTypeStr','double');
nodes(g,'Status record','Signal Routing/Mux',{'Tagged value/1','Value flag/1','Direction or pending/1','Direction flag/1','Hard value/1','Direction flag/1'},'Inputs','6');
unary(g,'Status log','Sinks/To Workspace','Status record/1','VariableName','direction61','SaveFormat','Array','MaxDataPoints','inf');
nodes(g,'Rate and direction status','Sinks/Scope',{'Tagged value/1','Direction or pending/1','Direction flag/1','Hard value/1'},'NumInputPorts','4');
Simulink.BlockDiagram.arrangeSystem(g);
end

function count=directed(g,c,L)
% 对同一原生子系统施加刚好等于 Z/D、刚刚跨界、负向及逐个撤销质量位的用例。
m='hrg_direction_status_test';assert(~bdIsLoaded(m));new_system(m);cl=onCleanup(@()close_system(m,0)); %#ok<NASGU>
D=L(1);Z=L(2);assert(D>Z && Z>0);e=8*eps(max(L));
pair=[0 0;Z Z;Z+e Z+e;-Z -Z;-Z-e -Z-e;0 D;-e D;0 -D;e -D;.3 .3;.3 .3;.01 .01];
ok=true(size(pair));ok(10,1)=false;ok(11,2)=false;count=size(pair,1);
assignin(get_param(m,'ModelWorkspace'),'c',c);set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime',num2str(count-1),'ReturnWorkspaceOutputs','on');
blk(m,'Test inputs','Ports & Subsystems/In1','PortDimensions','4','SampleTime','1');add_block(g,[m '/DUT']);wire(m,'Test inputs/1','DUT/1');
ts=timeseries([pair(:,1),double(ok(:,1)),pair(:,2),double(ok(:,2))],(0:count-1)');ts=setinterpmethod(ts,'zoh');
ds=Simulink.SimulationData.Dataset;ds=ds.addElement(ts,'Test inputs');in=Simulink.SimulationInput(m);in=in.setExternalInput(ds);
o=sim(in);[v,d,n,k]=timing61_release(pair,ok,L);
assert(isequaln(o.direction61,[v(:,4) n(:,4) d(:,4) k(:,4) v(:,3) n(:,3)]));
assert(isequal(d(1:11,4)',[0 0 1 0 -1 1 0 -1 0 0 0]));
end

function blk(p,n,lib,varargin)
add_block(['simulink/' lib],[p '/' n],varargin{:});
end
function wire(p,a,b)
add_line(p,a,b,'autorouting','on');
end
function unary(p,n,lib,a,varargin)
blk(p,n,lib,varargin{:});wire(p,a,[n '/1']);
end
function nodes(p,n,lib,inputs,varargin)
blk(p,n,lib,varargin{:});for j=1:numel(inputs),wire(p,inputs{j},sprintf('%s/%d',n,j));end
end
