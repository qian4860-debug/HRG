function report=timing60_native(project,folder)
% 在第59号原生闭环上增设多档角速率物理输入和双窗旁路发布门。保存可直接运行的带噪声斜坡工况。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(fileparts(mfilename('fullpath')),'timing60_protocol.json')));
m='hrg_dual_window_blind_native';assert(~bdIsLoaded(m),'请先保存并关闭同名已打开的模型。');
source=fullfile(project,'research','causal_rate_windows_20261128','hrg_causal_rate_native.slx');
c=timing60_physics(project,s.angles_deg(1),[0 8],s);[c.inputLevel,meta]=timing60_schedule(s,3);
c.p.noise_seed=meta.seeds(1);c.p.adc_dither_seeds=meta.seeds(2:3)';
temp=tempname;mkdir(temp);file=fullfile(temp,[m '.slx']);copyfile(source,file);load_system(file);
guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
assignin(get_param(m,'ModelWorkspace'),'c',c);p=[m '/Four electrode groups and COM'];
changeSchedule(p,s.frames);
names={'Drive state matrix','Drive voltage matrix','Four groups bleed and filter decay','AFE load connected','Effective aperture','First connected aperture'};
fields={'Ad','Bd','Af','As','pickoff','pickoff'};
for j=1:numel(fields)
    g=[p '/' names{j}];dropSources(g,{'Matrix 1','Matrix 2','Matrix 3'});
    % 稳定的系数张量在慢时钟选档，每一物理拍仍通过原有矩阵乘法推进状态。
    delete_line(g,'Level/1','Select matrix/1');delete_line(g,'Select matrix/1','Advance state/1');delete_block([g '/Select matrix']);
    blk(g,'Physical coefficients','Sources/Constant','Value',['c.bank.' fields{j}],'VectorParams1D','off');
    blk(g,'Matrix for active speed','Signal Routing/Selector','NumberOfDimensions','3','IndexMode','One-based', ...
        'IndexOptionArray',{'Select all','Select all','Index vector (port)'});
    link(g,'Physical coefficients/1','Matrix for active speed/1');link(g,'Level/1','Matrix for active speed/2');
    blk(g,'Two dimensional matrix','Math Operations/Reshape','OutputDimensionality','Customize', ...
        'OutputDimensions',sprintf('[size(c.bank.%s,1) size(c.bank.%s,2)]',fields{j},fields{j}));
    link(g,'Matrix for active speed/1','Two dimensional matrix/1');link(g,'Two dimensional matrix/1','Advance state/1');
    Simulink.BlockDiagram.arrangeSystem(g);
end
Simulink.BlockDiagram.arrangeSystem(p);
obs=[m '/Three angle observations/Candidate records/Causal angular rate'];gate=[obs '/Dual-window release'];
add_block('built-in/Subsystem',gate,'Description','只读取两个因果速率和各自的有效位。四列依次为短窗、长窗、同号、同号或双近零。');
nodes(obs,'Gate inputs','Signal Routing/Mux',{'Rate 80 ms/1','Flag 80 ms/1','Rate 240 ms/1','Flag 240 ms/1'},'Inputs','4');
buildGate(gate);link(obs,'Gate inputs/1','Dual-window release/1');Simulink.BlockDiagram.arrangeSystem(obs);
set_param(m,'Description','五电极分时复用。预置未知时刻的有限斜率反转，双窗发布器只读速率及质量位。');
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));
save_system(m);fixture=gateUnitTest(gate,c);fprintf('原生发布门边界检查通过，开始全程斜坡闭环。\n');
o=sim(m); level=o.physicalLevel; assert(isequal(level,[c.inputLevel;c.inputLevel(end)]));
f=o.angleCandidates; row=o.release60; assert(isequal(size(row),[s.frames 8]));
angle=split_bias_angle(f(:,4),f(:,9),c.frame*c.Ts,c.splitCalibration,.05);
[pair,ready]=timing59_rates(f(:,1),angle,all(f(:,[7 8 10])==1,2),c.frame*c.Ts);
[expected,ok]=timing60_publish(pair,ready,s.neutral_mrad_s);native=row(:,1:4);
assert(isequal(ok,logical(row(:,5:8))) && isequal(isnan(native),~ok));
delta=max(abs(expected(ok)-native(ok)));assert(delta<1e-7);
report=struct('revision',s.revision,'sequence',3,'beta_deg',s.angles_deg(1),'offset_16',[0 8], ...
    'time_s',f(:,1),'release_rate_mrad_s',native,'publish_bits',ok*[1;2;4;8], ...
    'physical_level',level(1:end-1),'clip_ticks',o.clipTicks,'physical_ticks',round(c.duration/c.Ts)+1, ...
    'native_matlab_delta_mrad_s',delta,'gate_unit_cases',fixture);
clear guard
copyfile(file,fullfile(folder,[m '.slx']));fid=fopen(fullfile(folder,'timing60_native.json'),'w','n','UTF-8');assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));fprintf('原生机电斜坡及四档发布核验完成。\n');
end

function changeSchedule(p,n)
% 运行时用帧计数器取当前物理输入档位，过最后一拍保持末值。真值只在电极对象内连接。
dropSources(p,{'Initial speed index','Speed change 1','Speed change 2','Speed change 3'});
set_param([p '/Physical speed index'],'Inputs','+');
blk(p,'Physical frame','Discrete/Unit Delay','InitialCondition','1','SampleTime','c.frame*c.Ts');
blk(p,'One frame','Sources/Constant','Value','1','SampleTime','c.frame*c.Ts');
nodes(p,'Next physical frame','Math Operations/Sum',{'Physical frame/1','One frame/1'},'Inputs','++');
blk(p,'Hold final input','Discontinuities/Saturation','LowerLimit','1','UpperLimit','numel(c.inputLevel)');
link(p,'Next physical frame/1','Hold final input/1');link(p,'Hold final input/1','Physical frame/1');
blk(p,'External input schedule','Sources/Constant','Value','c.inputLevel(:)');
blk(p,'Applied level','Signal Routing/Selector','NumberOfDimensions','1','IndexMode','One-based', ...
    'IndexOptionArray',{'Index vector (port)'},'InputPortWidth',num2str(n));
link(p,'External input schedule/1','Applied level/1');link(p,'Physical frame/1','Applied level/2');
link(p,'Applied level/1','Physical speed index/1');
end

function dropSources(p,names)
for j=1:numel(names)
    path=[p '/' names{j}];ph=get_param(path,'PortHandles');delete_line(get_param(ph.Outport,'Line'));delete_block(path);
end
end

function buildGate(g)
% 原生绝对值、符号、阈值比较与开关构成发布逻辑。严格门与双近零门均保持长窗数值及符号。
blk(g,'Rates and flags','Ports & Subsystems/In1');blk(g,'Channels','Signal Routing/Demux','Outputs','4');
link(g,'Rates and flags/1','Channels/1');blk(g,'Finite bound','Sources/Constant','Value','realmax');
blk(g,'Neutral limit','Sources/Constant','Value','c.neutral_mrad_s');blk(g,'Withheld','Sources/Constant','Value','NaN');
tags={'Short','Long'};
for j=1:2
    tag=tags{j};value=sprintf('Channels/%d',2*j-1);flag=sprintf('Channels/%d',2*j);
    blk(g,[tag ' magnitude'],'Math Operations/Abs');link(g,value,[tag ' magnitude/1']);
    blk(g,[tag ' sign'],'Math Operations/Sign');link(g,value,[tag ' sign/1']);
    nodes(g,[tag ' finite'],'Logic and Bit Operations/Relational Operator',{[tag ' magnitude/1'],'Finite bound/1'},'Operator','<=');
    nodes(g,[tag ' valid'],'Logic and Bit Operations/Logical Operator',{[tag ' finite/1'],flag},'Operator','AND','Inputs','2');
    nodes(g,[tag ' quiet'],'Logic and Bit Operations/Relational Operator',{[tag ' magnitude/1'],'Neutral limit/1'},'Operator','<=');
end
nodes(g,'Same sign','Logic and Bit Operations/Relational Operator',{'Short sign/1','Long sign/1'},'Operator','==');
nodes(g,'Both available','Logic and Bit Operations/Logical Operator',{'Short valid/1','Long valid/1'},'Operator','AND','Inputs','2');
nodes(g,'Both quiet','Logic and Bit Operations/Logical Operator',{'Short quiet/1','Long quiet/1'},'Operator','AND','Inputs','2');
nodes(g,'Same or quiet','Logic and Bit Operations/Logical Operator',{'Same sign/1','Both quiet/1'},'Operator','OR','Inputs','2');
nodes(g,'Agreement valid','Logic and Bit Operations/Logical Operator',{'Same sign/1','Both available/1'},'Operator','AND','Inputs','2');
nodes(g,'Neutral valid','Logic and Bit Operations/Logical Operator',{'Same or quiet/1','Both available/1'},'Operator','AND','Inputs','2');
rules={'Short','Long','Agreement','Neutral'};mask=cell(1,4);values=cell(1,4);
blk(g,'Issued rates','Sinks/Scope','NumInputPorts','4','Description','短窗、长窗、严格同号、同号或双近零。拒发位置为 NaN，单位 mrad/s。');
for j=1:4
    tag=rules{j};source='Channels/3';if j==1,source='Channels/1';end
    nodes(g,[tag ' output'],'Signal Routing/Switch',{source,[tag ' valid/1'],'Withheld/1'},'Criteria','u2 ~= 0');
    blk(g,[tag ' flag'],'Signal Attributes/Data Type Conversion','OutDataTypeStr','double');link(g,[tag ' valid/1'],[tag ' flag/1']);
    mask{j}=[tag ' flag/1'];values{j}=[tag ' output/1'];link(g,values{j},sprintf('Issued rates/%d',j));
end
nodes(g,'Release records','Signal Routing/Mux',[values mask],'Inputs','8');
blk(g,'Export release','Sinks/To Workspace','VariableName','release60','SaveFormat','Array','MaxDataPoints','inf');
link(g,'Release records/1','Export release/1');Simulink.BlockDiagram.arrangeSystem(g);
end

function fixture=gateUnitTest(g,c)
% 用独立根输入驱动交付的同一个门，覆盖近零边界、零符号、不可用与非有限值。
m='hrg_dual_gate_directed_test';assert(~bdIsLoaded(m));new_system(m);cleanup=onCleanup(@()close_system(m,0)); %#ok<NASGU>
pair=[0 0;.04 -.04;.05 -.05;.050001 -.05;.03 .06;NaN .02;Inf -.01;.05 0;-.09 -.04;.3 -.3;.2 .25;-.1 -.2;0 -.07];
ready=true(size(pair));ready(11,1)=false;ready(12,2)=false;n=size(pair,1);
assignin(get_param(m,'ModelWorkspace'),'c',c);set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime',num2str(n-1),'ReturnWorkspaceOutputs','on');
% 根输入数据集只接受有限实数，非有限工况在台架内部由原生 Constant 和 Switch 产生。
blk(m,'Pairs','Ports & Subsystems/In1','PortDimensions','6','SampleTime','1');add_block(g,[m '/Gate']);
blk(m,'Input fields','Signal Routing/Demux','Outputs','6');link(m,'Pairs/1','Input fields/1');
blk(m,'Not a number','Sources/Constant','Value','NaN');blk(m,'Infinite','Sources/Constant','Value','Inf');
nodes(m,'Inject NaN','Signal Routing/Switch',{'Not a number/1','Input fields/5','Input fields/1'},'Criteria','u2 ~= 0');
nodes(m,'Inject infinity','Signal Routing/Switch',{'Infinite/1','Input fields/6','Inject NaN/1'},'Criteria','u2 ~= 0');
nodes(m,'Observed pair','Signal Routing/Mux',{'Inject infinity/1','Input fields/2','Input fields/3','Input fields/4'},'Inputs','4');
link(m,'Observed pair/1','Gate/1');
val=pair(:,1);val(~isfinite(val))=0;
matrix=[val,double(ready(:,1)),pair(:,2),double(ready(:,2)),isnan(pair(:,1)),isinf(pair(:,1))];ts=timeseries(matrix,(0:n-1)');
ts=setinterpmethod(ts,'zoh');ds=Simulink.SimulationData.Dataset;ds=ds.addElement(ts,'Pairs');
in=Simulink.SimulationInput(m);in=in.setExternalInput(ds);o=sim(in);
[v,mask]=timing60_publish(pair,ready,c.neutral_mrad_s);assert(isequaln(o.release60,[v double(mask)]));
assert(isequal(mask(:,3)',logical([1 0 0 0 1 0 0 0 1 0 0 0 0])));
assert(isequal(mask(:,4)',logical([1 1 1 0 1 0 0 1 1 0 0 0 0])));
fixture=n;
end

function blk(p,n,lib,varargin)
add_block(['simulink/' lib],[p '/' n],varargin{:});
end
function link(p,a,b)
add_line(p,a,b,'autorouting','on');
end
function nodes(p,n,lib,inputs,varargin)
blk(p,n,lib,varargin{:});for j=1:numel(inputs),link(p,inputs{j},sprintf('%s/%d',n,j));end
end
