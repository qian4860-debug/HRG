function report=timing59_native(project,folder)
% 五电极原生动态闭环。仿真输入只切换机电系数，在线估计只接收实际发布的候选记录。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
model='hrg_causal_rate_native'; assert(~bdIsLoaded(model),'请先保存并关闭同名已打开模型。');
source=fullfile(project,'research','adc_timing_calibration_20261126','hrg_timing_calibration_native.slx');
seed=[876127 1307059 2871271]; c=timing59_setup(project,39.375,[0 8],seed,1);
% 在临时目录从干净母版构建；成功编译和验证后才替换交付模型。
build=tempname; mkdir(build); tmpModel=fullfile(build,[model '.slx']); copyfile(source,tmpModel);
load_system('simulink');load_system(tmpModel); closeModel=onCleanup(@()close_system(model,0)); %#ok<NASGU>
assignin(get_param(model,'ModelWorkspace'),'c',c);
set_param(model,'SolverMode','SingleTasking','SaveTime','off','SignalLogging','off', ...
    'Description','五电极分时复用。外部角速率在四段连续机电状态上切换，独立角度记录驱动 80/240 ms 因果角速率记分板。');
plant=[model '/Four electrode groups and COM']; schedule(plant);
names={'Drive state matrix','Drive voltage matrix','Four groups bleed and filter decay','AFE load connected','Effective aperture','First connected aperture'};
fields={'Ad','Bd','Af','As','pickoff','pickoff'};
for k=1:numel(names), replaceMatrix(plant,names{k},fields{k}); end
Simulink.BlockDiagram.arrangeSystem(plant);
records=[model '/Three angle observations/Candidate records'];
p=addGroup(records,'Causal angular rate','候选帧时钟下进行冻结频差补偿、滑动拟合和连续有效性判断。');
blk(p,'Candidate','Ports & Subsystems/In1'); buildEstimator(p);
wire(records,'Data/1','Causal angular rate/1'); Simulink.BlockDiagram.arrangeSystem(records);
clips=addGroup(model,'Converter clip counts','在转换器时钟逐拍累加 ADC、DAC 削顶位，保留最后一拍的累计值。');
for k=1:2
    name=sprintf('Clip %d',k); blk(clips,name,'Ports & Subsystems/In1','Port',num2str(k));
    value=[name ' as number']; blk(clips,value,'Signal Attributes/Data Type Conversion','OutDataTypeStr','double');
    wire(clips,[name '/1'],[value '/1']);
end
combine(clips,'Current ticks','Signal Routing/Mux',{'Clip 1 as number/1','Clip 2 as number/1'},'Inputs','2');
blk(clips,'Past count','Discrete/Unit Delay','InitialCondition','[0;0]','SampleTime','c.Ts');
combine(clips,'Total','Math Operations/Sum',{'Current ticks/1','Past count/1'},'Inputs','++');
wire(clips,'Total/1','Past count/1');logger(clips,'Final counts','clipTicks','Total/1','1');
wire(model,'Converters/3','Converter clip counts/1'); wire(model,'Converters/4','Converter clip counts/2');
Simulink.BlockDiagram.arrangeSystem(clips);Simulink.BlockDiagram.arrangeSystem(model);
blocks=find_system(model,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(model,'SFBlockType','MATLAB Function')));
save_system(model); fprintf('原生模型已生成，开始 %.2f s 全程逐拍仿真。\n',c.duration);
out=sim(model); f=out.angleCandidates; score=out.causalScore;
assert(size(f,1)==4*c.plateauFrames && isequal(score(:,1),f(:,1)));
dt=c.Ts*c.frame; good=all(f(:,[7 8 10])==1,2);
angle=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
[check,ready]=timing59_rates(f(:,1),angle,good,dt);
nativeRate=score(:,[3 5]); nativeReady=logical(score(:,[4 6])); mask=ready & nativeReady;
angleError=max(abs(score(:,2)-angle)); rateError=max(abs(nativeRate(mask)-check(mask)));
assert(isequal(ready,nativeReady) && isequal(isnan(nativeRate),~ready) && angleError<1e-10 && rateError<1e-7);
% 独立记录物理选择器的慢时钟；闭环测量记录没有这个输入。终点额外一帧沿用零速。
level=out.physicalLevel; expected=[repelem(c.levelOrder,c.plateauFrames) c.levelOrder(end)]';
assert(isequal(level,expected)); idx=find(diff(level)~=0);edges=idx(:)'*dt;
assert(max(abs(edges-c.eventTime_s))<1e-12);
counts=out.clipTicks; assert(numel(counts)==2);
report=struct('model',model,'rep',1,'polarity',1,'beta_deg',39.375,'offset_16',[0 8],'seeds',seed, ...
    'time_s',f(:,1),'angle_rad',score(:,2),'valid',good,'rate_mrad_s',nativeRate,'ready',nativeReady, ...
    'angle_delta_rad',angleError,'rate_delta_mrad_s',rateError,'measured_switch_s',edges, ...
    'adc_clip_ticks',counts(1),'dac_clip_ticks',counts(2),'physical_ticks',round(c.duration/c.Ts)+1);
clear closeModel
copyfile(tmpModel,fullfile(folder,[model '.slx']));
fid=fopen(fullfile(folder,'timing59_native.json'),'w','n','UTF-8'); assert(fid>=0);
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));
fprintf('原生闭环完成：%d 帧，角度异差 %.3g rad，窗口异差 %.3g mrad/s。\n',size(f,1),angleError,rateError);
end

function schedule(p)
% 三个帧界阶跃构成机电矩阵编号；改变的是科里奥利项及其离散投影。
blk(p,'Initial speed index','Sources/Constant','Value','c.levelOrder(1)','SampleTime','c.frame*c.Ts');
input={'Initial speed index/1'};
for j=1:3
    name=sprintf('Speed change %d',j);
    blk(p,name,'Sources/Step','Time',sprintf('c.eventTime_s(%d)',j),'Before','0', ...
        'After',sprintf('c.levelOrder(%d)-c.levelOrder(%d)',j+1,j),'SampleTime','c.frame*c.Ts');
    input{end+1}=[name '/1']; %#ok<AGROW>
end
combine(p,'Physical speed index','Math Operations/Sum',input,'Inputs','++++');
logger(p,'Record physical changes','physicalLevel','Physical speed index/1','inf');
end

function replaceMatrix(p,name,field)
% 系数选择发生在帧界，矩阵乘法仍按原 5.44 MHz 物理步执行。原状态延迟及全部接线端点保留。
old=[p '/' name]; ph=get_param(old,'PortHandles');
src=get_param(get_param(ph.Inport,'Line'),'SrcPortHandle');
dest=get_param(get_param(ph.Outport,'Line'),'DstPortHandle');
delete_line(get_param(ph.Outport,'Line'));delete_line(get_param(ph.Inport,'Line'));
delete_block(old); g=addGroup(p,name,'负、零、正角速率对应三个离散矩阵。物理记忆位于本子系统外，全程连续。');
blk(g,'Vector','Ports & Subsystems/In1','Port','1');blk(g,'Level','Ports & Subsystems/In1','Port','2');
blk(g,'Result','Ports & Subsystems/Out1');
sources={'Level/1'};
for i=1:3
    label=sprintf('Matrix %d',i);
    blk(g,label,'Sources/Constant','Value',sprintf('c.level(%d).%s',i,field),'VectorParams1D','off');
    sources{end+1}=[label '/1']; %#ok<AGROW>
end
combine(g,'Select matrix','Signal Routing/Multiport Switch',sources,'Inputs','3','DataPortOrder','One-based contiguous');
combine(g,'Advance state','Math Operations/Product',{'Select matrix/1','Vector/1'},'Multiplication','Matrix(*)','Inputs','**');
% Matrix(*) 产生列矩阵，恢复母版 Matrix(K*u) 输出的一维向量端口形式。
blk(g,'Vector output','Math Operations/Reshape','OutputDimensionality','1-D array');
wire(g,'Advance state/1','Vector output/1');wire(g,'Vector output/1','Result/1');
now=get_param(g,'PortHandles');add_line(p,src,now.Inport(1),'autorouting','on');
wire(p,'Physical speed index/1',[name '/2']);
for to=dest(:)',add_line(p,now.Outport,to,'autorouting','on');end
Simulink.BlockDiagram.arrangeSystem(g);
end

function buildEstimator(p)
% 候选记录第1列为发布时间，第4列为量化四倍角，第9列为累计机体角。真值不进入本模块。
blk(p,'Fields','Signal Routing/Demux','Outputs','10');wire(p,'Candidate/1','Fields/1');
for k=[2 3 5 6]
    nm=sprintf('Diagnostic %d',k); blk(p,nm,'Sinks/Terminator');wire(p,sprintf('Fields/%d',k),[nm '/1']);
end
blk(p,'One','Sources/Constant','Value','1');blk(p,'Zero','Sources/Constant','Value','0');
blk(p,'Unavailable','Sources/Constant','Value','NaN');
blk(p,'Double phase','Math Operations/Gain','Gain','2');wire(p,'Fields/4','Double phase/1');
basis={'One/1'};
for src={'Fields/4','Double phase/1'}
    for trig={'cos','sin'}
        tag=sprintf('%s basis %d',trig{1},numel(basis));
        blk(p,tag,'Math Operations/Trigonometric Function','Operator',trig{1});wire(p,src{1},[tag '/1']);basis{end+1}=[tag '/1']; %#ok<AGROW>
    end
end
combine(p,'Phase basis','Signal Routing/Mux',basis,'Inputs','5');
blk(p,'Frozen bias increment','Math Operations/Gain','Gain','transpose(c.biasWeights)*c.frame*c.Ts','Multiplication','Matrix(K*u)');
wire(p,'Phase basis/1','Frozen bias increment/1');blk(p,'Past bias angle','Discrete/Unit Delay','InitialCondition','0','SampleTime','-1');
combine(p,'Accumulate bias','Math Operations/Sum',{'Past bias angle/1','Frozen bias increment/1'},'Inputs','++');
wire(p,'Accumulate bias/1','Past bias angle/1');
combine(p,'Corrected body angle','Math Operations/Sum',{'Fields/9','Past bias angle/1'},'Inputs','+-');
blk(p,'Maximum number','Sources/Constant','Value','realmax');
blk(p,'Angle magnitude','Math Operations/Abs');wire(p,'Corrected body angle/1','Angle magnitude/1');
combine(p,'Finite angle','Logic and Bit Operations/Relational Operator',{'Angle magnitude/1','Maximum number/1'},'Operator','<=');
combine(p,'Frame valid','Logic and Bit Operations/Logical Operator',{'Fields/7','Fields/8','Fields/10','Finite angle/1'},'Inputs','4','Operator','AND');
% 相邻时间戳跨帧或出现无效候选时，窗口须重新积满；当前有效样本可作为新窗口首帧。
blk(p,'Previous time','Discrete/Unit Delay','InitialCondition','-1','SampleTime','-1'); wire(p,'Fields/1','Previous time/1');
blk(p,'Frame period','Sources/Constant','Value','c.frame*c.Ts');
combine(p,'Time error','Math Operations/Sum',{'Fields/1','Previous time/1','Frame period/1'},'Inputs','+--');
blk(p,'Absolute time error','Math Operations/Abs');wire(p,'Time error/1','Absolute time error/1');
blk(p,'Clock tolerance','Sources/Constant','Value','max(1e-12,1e-7*c.frame*c.Ts)');
combine(p,'Consecutive time','Logic and Bit Operations/Relational Operator',{'Absolute time error/1','Clock tolerance/1'},'Operator','<');
blk(p,'Past frame count','Discrete/Unit Delay','InitialCondition','0','SampleTime','-1');
combine(p,'Carry count','Signal Routing/Switch',{'Past frame count/1','Consecutive time/1','Zero/1'},'Criteria','u2 ~= 0');
combine(p,'Add frame','Math Operations/Sum',{'Carry count/1','One/1'},'Inputs','++');
blk(p,'Bound count','Discontinuities/Saturation','UpperLimit','max(c.windowFrames)','LowerLimit','0');wire(p,'Add frame/1','Bound count/1');
combine(p,'Usable count','Signal Routing/Switch',{'Bound count/1','Frame valid/1','Zero/1'},'Criteria','u2 ~= 0');
wire(p,'Usable count/1','Past frame count/1');
combine(p,'Filter sample','Signal Routing/Switch',{'Corrected body angle/1','Frame valid/1','Zero/1'},'Criteria','u2 ~= 0');
cols={'Fields/1','Corrected body angle/1'};
blk(p,'Rolling rate scopes','Sinks/Scope','NumInputPorts','2','Description','实际发布的短窗和长窗速率，单位 mrad/s。未积满时输出 NaN。');
for j=1:2
    ms=[80 240]; suffix=sprintf('%d ms',ms(j)); fir=['OLS ' suffix]; threshold=['Length ' suffix]; ready=['Ready ' suffix]; issued=['Rate ' suffix]; numeric=['Flag ' suffix];
    blk(p,fir,'Discrete/Discrete FIR Filter','Coefficients',sprintf('fliplr(c.fit%d(end-c.windowFrames(%d)+1:end))',ms(j),j));
    wire(p,'Filter sample/1',[fir '/1']);
    blk(p,threshold,'Sources/Constant','Value',sprintf('c.windowFrames(%d)',j));
    combine(p,ready,'Logic and Bit Operations/Relational Operator',{'Usable count/1',[threshold '/1']},'Operator','>=');
    combine(p,issued,'Signal Routing/Switch',{[fir '/1'],[ready '/1'],'Unavailable/1'},'Criteria','u2 ~= 0');
    blk(p,numeric,'Signal Attributes/Data Type Conversion','OutDataTypeStr','double');wire(p,[ready '/1'],[numeric '/1']);
    wire(p,[issued '/1'],sprintf('Rolling rate scopes/%d',j));cols=[cols {[issued '/1'],[numeric '/1']}]; %#ok<AGROW>
end
combine(p,'Score row','Signal Routing/Mux',cols,'Inputs','6');logger(p,'Export rolling results','causalScore','Score row/1','inf');
Simulink.BlockDiagram.arrangeSystem(p);
end

function g=addGroup(p,name,desc)
% 以原生子系统封装一个可独立查看的机电或估计节点。
g=[p '/' name];add_block('built-in/Subsystem',g,'Description',desc);
end
function blk(p,name,library,varargin)
add_block(['simulink/' library],[p '/' name],varargin{:});
end
function wire(p,from,to)
add_line(p,from,to,'autorouting','on');
end
function combine(p,name,library,inputs,varargin)
blk(p,name,library,varargin{:});
for i=1:numel(inputs),wire(p,inputs{i},sprintf('%s/%d',name,i));end
end
function logger(p,name,variable,from,limit)
blk(p,name,'Sinks/To Workspace','VariableName',variable,'SaveFormat','Array','MaxDataPoints',limit);wire(p,from,[name '/1']);
end
