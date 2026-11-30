function report=timing62_native(project,folder)
% 用原生 FIR、比较器和开关扩展五电极分时复用闭环。默认 ±0.01 mrad/s 台阶，四个方向出口共用 240 ms 数值。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
here=fileparts(mfilename('fullpath'));s=jsondecode(fileread(fullfile(here,'timing62_protocol.json')));
cal=jsondecode(fileread(fullfile(here,'timing62_calibration.json')));
addpath(fullfile(project,'research','direction_status_blind_20261130'),'-end');
m='hrg_matched_direction_windows_native';assert(~bdIsLoaded(m),'请保存并关闭同名模型。');
source=fullfile(project,'research','dual_window_blind_20261129','hrg_dual_window_blind_native.slx');
tmp=tempname;mkdir(tmp);file=fullfile(tmp,[m '.slx']);copyfile(source,file);load_system(file);
guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
c=timing61_physics(project,s,s.holdout.angles_deg(1),[0 8],'holdout');
dt=c.frame*c.Ts;c.windowFrames=round(s.windows_s(:)'/dt);c.dirD=cal.D(:)';c.dirZ=cal.Z;
% FIR 系数按时间从旧到新排列，块参数中翻转一次。计数上限跟随最长窗，短窗可独立恢复。
u=(0:c.windowFrames(3)-1)-(c.windowFrames(3)-1)/2;c.fit480=1000*u/(dt*(u*u'));
[c,~]=configure(c,s,5);assignin(get_param(m,'ModelWorkspace'),'c',c);
set_param([m '/Four electrode groups and COM/Applied level'],'InputPortWidth','numel(c.inputLevel)');
base=[m '/Three angle observations/Candidate records/Causal angular rate'];gate=[base '/Matched direction windows'];
node(base,'OLS 480 ms','Discrete/Discrete FIR Filter',{'Filter sample/1'},'Coefficients','fliplr(c.fit480)');
node(base,'Length 480 ms','Sources/Constant',{},'Value','c.windowFrames(3)');
node(base,'Ready 480 ms','Logic and Bit Operations/Relational Operator',{'Usable count/1','Length 480 ms/1'},'Operator','>=');
node(base,'Rate 480 ms','Signal Routing/Switch',{'OLS 480 ms/1','Ready 480 ms/1','Unavailable/1'},'Criteria','u2 ~= 0');
node(base,'Flag 480 ms','Signal Attributes/Data Type Conversion',{'Ready 480 ms/1'},'OutDataTypeStr','double');
node(base,'Direction inputs','Signal Routing/Mux',{'Rate 80 ms/1','Flag 80 ms/1','Rate 240 ms/1','Flag 240 ms/1', ...
    'Rate 480 ms/1','Flag 480 ms/1'},'Inputs','6');
add_block('built-in/Subsystem',gate,'Description','相同静止预算下的两个方向窗，正向 +1，负向 −1，待确认 0。数值口独立使用 240 ms。');
buildGate(gate);add_line(base,'Direction inputs/1','Matched direction windows/1','autorouting','on');
Simulink.BlockDiagram.arrangeSystem(base);
set_param(m,'Description','第62号。默认 ±0.01 mrad/s，direction62 的第1/2列为数值和有效位，第3/4列为480 ms估计和有效位，第5至8列为两档预算下的方向。');
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));save_system(m);
fixture=gateTest(gate,c);gaps=gapTest(base,c);rows={};
for k=[5 3]
    [run,meta]=configure(c,s,k);in=Simulink.SimulationInput(m);in=in.setVariable('c',run,'Workspace',m);
    o=sim(in);f=o.angleCandidates;log=o.direction62;old=o.causalScore;
    r=[old(:,[3 5]),log(:,3)];ok=logical([old(:,[4 6]),log(:,4)]);
    [v,d]=timing62_release(r,ok,c.dirD,c.dirZ);assert(isequaln(log,[v isfinite(v) r(:,3) ok(:,3) d]));
    good=all(f(:,[7 8 10])==1,2);angle=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
    [ref,ready]=timing59_rates(f(:,1),angle,good,dt,s.windows_s(:)');
    assert(isequal(ready,ok) && isequal(isfinite(r),ready));
    delta=max(abs(r(ready)-ref(ready)));assert(delta<1e-7);
    ix=o.physicalLevel;assert(isequal(ix,[run.inputLevel;run.inputLevel(end)]) && size(r,1)==s.holdout.frames);
    grid=run.rateGrid_urad_s(:);
    rows{end+1}=struct('seq',k,'beta_deg',s.holdout.angles_deg(1),'offset_16',[0 8],'family',meta.family, ...
        't',f(:,1),'physical_urad_s',grid(ix(1:end-1)),'rates',r,'numeric',log(:,1),'numeric_valid',logical(log(:,2)), ...
        'direction',log(:,5:8),'ready_bits',ok*[1;2;4],'clip_ticks',o.clipTicks,'own_angle_fit_max_delta',delta); %#ok<AGROW>
    fprintf('Native %s %d frames, max fit delta %.3g mrad/s.\n',meta.family,size(f,1),delta);
end
report=struct('revision',s.revision,'gate_cases',fixture,'gap_test',gaps,'runs',[rows{:}]);clear guard
copyfile(file,fullfile(folder,[m '.slx']));fid=fopen(fullfile(folder,'timing62_native.json'),'w','n','UTF-8');assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));
end

function [cfg,meta]=configure(cfg,s,k)
% 每次原生运行独立配置同一物理激励状态表及 ADC 两路抖动种子。
[cfg.inputLevel,meta]=timing61_schedule(s,k,cfg.rateGrid_urad_s);
cfg.p.noise_seed=meta.seeds(1);cfg.p.adc_dither_seeds=meta.seeds(2:3)';
end

function buildGate(g)
node(g,'Measurements','Ports & Subsystems/In1',{});
node(g,'Fields','Signal Routing/Demux',{'Measurements/1'},'Outputs','6');
node(g,'Largest finite','Sources/Constant',{},'Value','realmax');
node(g,'No number','Sources/Constant',{},'Value','NaN');node(g,'Pending','Sources/Constant',{},'Value','0');
name={'Short','W240','W480'};
for j=1:3
    n=name{j};v=sprintf('Fields/%d',2*j-1);flag=sprintf('Fields/%d',2*j);
    node(g,[n ' abs'],'Math Operations/Abs',{v});
    node(g,[n ' finite'],'Logic and Bit Operations/Relational Operator',{[n ' abs/1'],'Largest finite/1'},'Operator','<=');
    node(g,[n ' valid'],'Logic and Bit Operations/Logical Operator',{flag,[n ' finite/1']},'Operator','AND','Inputs','2');
end
cols={};rate={'Fields/3','Fields/5'};
for w=1:2
    n=name{w+1};
    node(g,[n ' number'],'Signal Routing/Switch',{rate{w},[n ' valid/1'],'No number/1'},'Criteria','u2 ~= 0');
    node(g,[n ' flag'],'Signal Attributes/Data Type Conversion',{[n ' valid/1']},'OutDataTypeStr','double');
    cols=[cols,{[n ' number/1'],[n ' flag/1']}]; %#ok<AGROW>
    node(g,[n ' delta'],'Math Operations/Sum',{'Fields/1',rate{w}},'Inputs','+-');
    node(g,[n ' abs delta'],'Math Operations/Abs',{[n ' delta/1']});
    node(g,[n ' D'],'Sources/Constant',{},'Value',sprintf('c.dirD(%d)',w));
    node(g,[n ' agrees'],'Logic and Bit Operations/Relational Operator',{[n ' abs delta/1'],[n ' D/1']},'Operator','<=');
    node(g,[n ' sign'],'Math Operations/Sign',rate(w));
    needed={'Short valid/1','W240 valid/1',[n ' agrees/1']};if w==2,needed{end+1}='W480 valid/1';end
    node(g,[n ' usable'],'Logic and Bit Operations/Logical Operator',needed,'Operator','AND','Inputs',num2str(numel(needed)));
end
for b=1:2
    for w=1:2
        n=name{w+1};tag=sprintf('%s B%d',n,b);
        node(g,[tag ' Z'],'Sources/Constant',{},'Value',sprintf('c.dirZ(%d,%d)',w,b));
        node(g,[tag ' exceeds'],'Logic and Bit Operations/Relational Operator',{[n ' abs/1'],[tag ' Z/1']},'Operator','>');
        node(g,[tag ' confirmed'],'Logic and Bit Operations/Logical Operator',{[n ' usable/1'],[tag ' exceeds/1']},'Operator','AND','Inputs','2');
        node(g,[tag ' direction'],'Signal Routing/Switch',{[n ' sign/1'],[tag ' confirmed/1'],'Pending/1'},'Criteria','u2 ~= 0');
        cols{end+1}=[tag ' direction/1']; %#ok<AGROW>
    end
end
node(g,'Record','Signal Routing/Mux',cols,'Inputs','8');
node(g,'Direction log','Sinks/To Workspace',{'Record/1'},'VariableName','direction62','SaveFormat','Array','MaxDataPoints','inf');
node(g,'Numeric and two directions','Sinks/Scope',cols([1 5 6]),'NumInputPorts','3', ...
    'Description','从上到下观察 240 ms 数值、5% 预算下 240 ms 与 480 ms 的方向。');
Simulink.BlockDiagram.arrangeSystem(g);
end

function count=gateTest(g,c)
% 输入端对每个冻结的阈值检验等于与刚刚跨界，附加两个估计异号、独立质量位、无穷及空值。
D=c.dirD;Z=c.dirZ;e=16*eps(max(D));rows=[];target=[];want=[];
for b=1:2
    for w=1:2
        z=Z(w,b);delta=D(w);col=2*(b-1)+w;assert(delta>z);
        rates=[z z z;z+e z+e z+e;-z -z -z;-z-e -z-e -z-e;0 delta delta;-e delta delta];
        rows=[rows;rates];target=[target;repmat(col,6,1)];want=[want;0;1;0;-1;1;0]; %#ok<AGROW>
    end
end
testAmp=(max(Z,[],'all')+min(D))/2;assert(testAmp>max(Z,[],'all') && testAmp<min(D));
rows=[rows;0 testAmp -testAmp;repmat(.3,3,3);NaN .3 .3;.3 Inf .3;.3 .3 -Inf];count=size(rows,1);
ok=true(size(rows));for j=1:3,ok(25+j,j)=false;end
signal=zeros(count,6);signal(:,1:2:end)=rows;signal(:,2:2:end)=ok;
o=fixtureSim('hrg_matched_gate_test',g,c,signal,(0:count-1)',1);
[v,d]=timing62_release(rows,ok,D,Z);valid480=ok(:,3)&isfinite(rows(:,3));r480=rows(:,3);r480(~valid480)=NaN;
assert(isequaln(o.direction62,[v isfinite(v) r480 valid480 d]));
assert(isequal(d(sub2ind(size(d),(1:24)',target)),want) && isequal(d(25,:),[1 -1 1 -1]));
end

function out=gapTest(base,c)
% 复制实际因果估计子系统，在已知匀速斜坡上分别撤销三种质量位，最后丢一个时间戳。
c.biasWeights=zeros(5,1);dt=c.frame*c.Ts;n=5000;clock=(0:n-1)'*dt;
t=clock+(c.validEnd+c.adcLatency)*c.Ts;bad=[1020 1980 2940];gap=3900;t(gap:end)=t(gap:end)+dt;
angle=.3e-3*t;rows=zeros(n,10);rows(:,1)=t;rows(:,9)=angle;flags=[7 8 10];rows(:,flags)=1;
for j=1:3,rows(bad(j),flags(j))=0;end
o=fixtureSim('hrg_matched_gap_test',base,c,rows,clock,dt);log=o.direction62;old=o.causalScore;
r=[old(:,[3 5]) log(:,3)];ok=logical([old(:,[4 6]) log(:,4)]);
[ref,ready]=timing59_rates(t,angle,all(rows(:,flags)==1,2),dt,[.08 .24 .48]);
assert(isequal(ready,ok) && isequal(ready,isfinite(r)));
delta=max(abs(ref(ready)-r(ready)));assert(delta<1e-7 && max(abs(r(ready)-.3))<1e-7);
[v,d]=timing62_release(r,ready,c.dirD,c.dirZ);assert(isequaln(log,[v isfinite(v) r(:,3) ready(:,3) d]));
for j=1:3
    w=c.windowFrames(j);assert(find(ready(:,j),1)==w);
    for i=bad,assert(ready(i-1,j) && ~any(ready(i:i+w-1,j)) && ready(i+w,j));end
    assert(ready(gap-1,j) && ~any(ready(gap:gap+w-2,j)) && ready(gap+w-1,j));
end
count=nnz(isfinite(v)&~ready(:,3));assert(count==5*(816-408));
out=struct('frames',n,'window_frames',c.windowFrames,'invalid_indices1',bad,'timestamp_gap_index1',gap, ...
    'initial_ready_indices1',c.windowFrames,'invalid_recovery_indices1',bad(:)+c.windowFrames, ...
    'timestamp_recovery_indices1',gap-1+c.windowFrames,'numeric_valid_480_pending_frames',count,'max_delta_mrad_s',delta);
end

function o=fixtureSim(m,source,c,values,clock,dt)
% 台架只从顶层输入口送入测试序列，估计器和状态门块均复制自交付模型。
assert(~bdIsLoaded(m));new_system(m);guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
assignin(get_param(m,'ModelWorkspace'),'c',c);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(dt,17),'StopTime',num2str(clock(end),17),'ReturnWorkspaceOutputs','on');
% Simulink 的外部数据集要求有限数。把 NaN、±Inf 的测试条件送成有限的选择位，
% 再在台架内部用原生常数块还原异常值，使被测子系统实际收到这些特殊浮点值。
bad=~isfinite(values);special=find(any(bad,1));width=size(values,2);external=values;external(bad)=0;
external=[external,double(bad(:,special))];
node(m,'Inputs','Ports & Subsystems/In1',{},'PortDimensions',num2str(size(external,2)),'SampleTime',num2str(dt,17));
upstream='Inputs/1';
if ~isempty(special)
    node(m,'Case fields','Signal Routing/Demux',{upstream},'Outputs',num2str(size(external,2)));
    fields=arrayfun(@(j)sprintf('Case fields/%d',j),1:width,'UniformOutput',false);
    for j=1:numel(special)
        col=special(j);v=values(bad(:,col),col);assert(isequaln(v,repmat(v(1),size(v))));
        tag=sprintf('Fault %d',j);node(m,tag,'Sources/Constant',{},'Value',num2str(v(1)));
        name=[tag ' switch'];node(m,name,'Signal Routing/Switch',{[tag '/1'],sprintf('Case fields/%d',width+j),fields{col}},'Criteria','u2 ~= 0');
        fields{col}=[name '/1'];
    end
    node(m,'Case vector','Signal Routing/Mux',fields,'Inputs',num2str(width));upstream='Case vector/1';
end
add_block(source,[m '/DUT']);add_line(m,upstream,'DUT/1');
ts=timeseries(external,clock);ts=setinterpmethod(ts,'zoh');ds=Simulink.SimulationData.Dataset;ds=ds.addElement(ts,'Inputs');
in=Simulink.SimulationInput(m);in=in.setExternalInput(ds);o=sim(in);
end

function node(p,n,lib,inputs,varargin)
% 通过标准库路径实例化块并接线，保证图中每个数学运算和判决都能逐节点查看。
add_block(['simulink/' lib],[p '/' n],varargin{:});
for i=1:numel(inputs),add_line(p,inputs{i},sprintf('%s/%d',n,i),'autorouting','on');end
end
