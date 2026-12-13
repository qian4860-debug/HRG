function modelPath = tdm_residual_build_observer(d, holdoutLimit_V, outDir, model)
% 生成独立的原生 Simulink 分时窗口残差观测器。
% 每拍输入一个 X 样本、一个 Y 样本和当拍过载标志。帧末 FrameEnd 有效时才读取各估计量。
% 相位、模板和投影矩阵在离线标定时确定，运行时只用逐拍 FIR 和门控。
arguments
    d (1,1) struct
    holdoutLimit_V (1,1) double {mustBePositive}
    outDir (1,:) char = fullfile(fileparts(mfilename('fullpath')),'models')
    model (1,:) char = 'hrg_tdm_residual_observer'
end

obs.sampleCount = size(d.jointCarrierMap,2);
assert(obs.sampleCount > 1 && isequal(size(d.jointCarrierMap),[2 obs.sampleCount]) && ...
    isequal(size(d.lateCarrierMap),[2 obs.sampleCount]) && ...
    size(d.holdoutErrorMap,2) == obs.sampleCount && numel(d.lateMask) == obs.sampleCount, ...
    '残差设计矩阵与观测器窗口长度不一致。');
obs.jointCarrierMap = d.jointCarrierMap;
obs.lateCarrierMap = d.lateCarrierMap;
obs.holdoutErrorMap = d.holdoutErrorMap;
obs.holdoutCount = size(d.holdoutErrorMap,1);
if obs.holdoutCount == 0
    % 留出集合为空时仍保留定长诊断端口，联合通路由设计门禁禁止。
    obs.holdoutErrorMap = zeros(1,obs.sampleCount);
end
obs.holdoutMean = ones(1,size(obs.holdoutErrorMap,1))/max(1,obs.holdoutCount);
obs.allMask = ones(1,obs.sampleCount);
obs.lateMask = double(d.lateMask(:).');
obs.jointDesignOK = logical(d.jointDesignOK) && obs.holdoutCount > 0;
obs.lateDesignOK = logical(d.lateDesignOK);
obs.holdoutLimit = holdoutLimit_V;

% 试验回放可使用独立名称，与已打开的交付模型并存。
assert(isvarname(model),'原生观测器需要有效的模型名。');
assert(~bdIsLoaded(model),'生成前请先关闭已打开的 %s。',model);
if ~isfolder(outDir), mkdir(outDir); end
load_system('simulink');
new_system(model);
cleanup = onCleanup(@() close_system(model,0));
assignin(get_param(model,'ModelWorkspace'),'obs',obs);
set_param(model,'Solver','FixedStepDiscrete','SolverType','Fixed-step','FixedStep','1', ...
    'StopTime','obs.sampleCount-1','SaveTime','off','SaveOutput','on','OutputSaveName','yout', ...
    'SaveFormat','Dataset','SignalLogging','on','SignalLoggingName','logsout', ...
    'ReturnWorkspaceOutputs','on');
set_param(model,'Description',sprintf('原生分时残差观测器，%d 个样本/帧，留出 RMS 门限 %.6g V。', ...
    obs.sampleCount,obs.holdoutLimit));

% 逐拍 FIR 系数按时间逆序，帧末时刻点积与整帧离线投影完全同义。
axesName={'X','Y'}; iqName={'I','Q'};
limit = constant(model,'Held-out limit V','obs.holdoutLimit');
for k=1:2
    ax=axesName{k};
    frame=add(model,[ax ' voltage V'],'Ports & Subsystems/In1','Port',num2str(k), ...
        'PortDimensions','1','SampleTime','1','OutDataTypeStr','double');
    ms = residualPower(model,ax,frame,size(obs.holdoutErrorMap,1));
    rms{k} = unary(model,[ax ' RMS'],'Math Operations/Math Function',ms,'Operator','sqrt');
    good{k} = compare(model,[ax ' holdout OK'],'<=',rms{k},limit);
    for q=1:2
        n=[ax iqName{q}];
        joint{k,q}=projection(model,[n ' joint'],sprintf('obs.jointCarrierMap(%d,:)',q),frame);
        late{k,q}=projection(model,[n ' late'],sprintf('obs.lateCarrierMap(%d,:)',q),frame);
        logNode(model,joint{k,q},['joint_' n]);
        logNode(model,late{k,q},['late_' n]);
    end
end
holdoutOK=logic(model,'Both axes valid','AND',good);
add(model,'Clipped','Ports & Subsystems/In1','Port','3', ...
    'PortDimensions','1','SampleTime','1','OutDataTypeStr','boolean');
clipped = unary(model,'Clips to numbers','Signal Attributes/Data Type Conversion', ...
    'Clipped','OutDataTypeStr','double');
anyClip = projection(model,'Full window clip count','obs.allMask',clipped);
lateClip = projection(model,'Late window clip count','obs.lateMask',clipped);
zero = constant(model,'Zero clips','0');
eligible = logic(model,'Joint candidate eligible','AND', ...
    {compare(model,'Full window clear','==',anyClip,zero), ...
    constant(model,'Joint rank and information valid','obs.jointDesignOK')});
jointOK = logic(model,'Joint candidate valid','AND',{eligible,holdoutOK});
lateOK = logic(model,'Late candidate valid','AND', ...
    {compare(model,'Late window clear','==',lateClip,zero), ...
    constant(model,'Late carrier rank valid','obs.lateDesignOK')});
fallback = pick(model,'Late or invalid mode',constant(model,'Late mode','1'), ...
    lateOK,constant(model,'Invalid mode','0'));
mode = pick(model,'Selected mode',constant(model,'Joint mode','2'),jointOK,fallback);

unavailable=constant(model,'Unavailable','NaN');
% 稳定的末拍脉冲与输入同步。前 N-1 拍只供观察，禁止当作完整帧发布。
clock=add(model,'Sample index','Sources/Digital Clock','SampleTime','1');
last=constant(model,'Final index','obs.sampleCount-1');
width=constant(model,'Frame length','obs.sampleCount');
slot=connect(model,'Frame position','Math Operations/Math Function',{clock,width},'Operator','mod');
outputs=cell(10,2);
outputs(10,:)={'FrameEnd',compare(model,'Last sample','==',slot,last)};
for k=1:2
    ax=axesName{k};
    rmsOut=pick(model,[ax ' RMS available'],rms{k},eligible,unavailable);
    outputs(4+k,:)={['HoldoutRMS_' ax '_V'],rmsOut};
    logNode(model,rmsOut,['holdout_rms_' ax '_V']);
    for q=1:2
        n=[ax iqName{q}];
        safe=pick(model,[n ' late valid'],late{k,q},lateOK,unavailable);
        outputs(2*(k-1)+q,:)={n,pick(model,[n ' selected'],joint{k,q},jointOK,safe)};
    end
end
outputs(7:9,:)={'Mode',mode;'JointOK',jointOK;'LateOK',lateOK};
for k = 1:size(outputs,1)
    name = outputs{k,1};
    add(model,name,'Ports & Subsystems/Out1','Port',num2str(k));
    line = wire(model,outputs{k,2},name,1);
    set_param(line,'Name',name);
end
add(model,'Estimate mode display','Sinks/Display');
wire(model,mode,'Estimate mode display',1);
logNode(model,mode,'observer_mode');
logNode(model,anyClip,'full_clip_count');
logNode(model,lateClip,'late_clip_count');
Simulink.BlockDiagram.arrangeSystem(model);
addDescription(model);
modelPath = fullfile(outDir,[model '.slx']);
save_system(model,modelPath);
end

function addDescription(model)
% 原生图上说明矩阵输入的量纲与回退编码。
positions = get_param(find_system(model,'SearchDepth',1,'Type','Block'),'Position');
positions = vertcat(positions{:});
left = min(positions(:,1));
top = min(positions(:,2))-110;
lines = {
    '分时窗口残差观测器'
    '每拍输入 X/Y 标量电压和过载标志，仅在 FrameEnd 置位时判读九项输出。'
    '留出检验使用独立训练拟合，过关后用全窗联合估计。'
    'Mode 2 使用联合估计，Mode 1 使用晚窗基线，Mode 0 表示当前帧无效。'
    };
note = Simulink.Annotation(model,strjoin(lines,newline));
note.FontSize = 12;
note.BackgroundColor = 'lightBlue';
note.Position = [left top left+750 top+92];
end

function logNode(model, node, label)
% 运行后可在 Data Inspector 中核对各级波形和门禁。
ports = get_param([model '/' node],'PortHandles');
set_param(ports.Outport(1),'DataLogging','on', ...
    'DataLoggingNameMode','Custom','DataLoggingName',label);
end

function name = pick(model, name, pass, gate, fail)
name = connect(model,name,'Signal Routing/Switch',{pass,gate,fail},'Criteria','u2 ~= 0');
end

function name = compare(model, name, operator, left, right)
name = connect(model,name,'Logic and Bit Operations/Relational Operator',{left,right},'Operator',operator);
end

function name = logic(model, name, operator, sources)
name = connect(model,name,'Logic and Bit Operations/Logical Operator',sources, ...
    'Operator',operator,'Inputs',num2str(numel(sources)));
end

function name = projection(model,name,gain,source)
% 设计矩阵每行以新样本在前的 FIR 系数表示，不合并多轴输入。
name=unary(model,name,'Discrete/Discrete FIR Filter',source,'Coefficients',['fliplr(' gain ')']);
end

function name=residualPower(model,ax,frame,count)
% 留出矩阵的每行独立做点积和平方。每组最多二十项，维持标量互联。
name=[ax ' holdout power'];outer=[model '/' name];
add_block('built-in/Subsystem',outer,'Position',[40 450 200 510]);
add(outer,'V','Ports & Subsystems/In1','PortDimensions','1');
nGroup=ceil(count/20);
partials=cell(1,nGroup);
for g=1:nGroup
    partials{g}=sprintf('Rows %03d to %03d',20*g-19,min(20*g,count));
    cellName=[outer '/' partials{g}];
    y=120*g;
    add_block('built-in/Subsystem',cellName,'Position',[230 y 400 y+60]);
    add_block('built-in/Inport',[cellName '/V'],'PortDimensions','1','Position',[30 60 60 74]);
    rows=(20*g-19):min(20*g,count);n=numel(rows);
    signs=repmat('+',1,n);if n==1,signs='1';end
    add_block('built-in/Sum',[cellName '/Sum'],'Inputs',signs,'IconShape','rectangular','Position',[550 40 600 40+60*n]);
    for i=1:n
        label=sprintf('Residual %03d',rows(i));sq=sprintf('Square %03d',rows(i));top=60*i;
        add_block('simulink/Discrete/Discrete FIR Filter',[cellName '/' label], ...
            'Coefficients',sprintf('fliplr(obs.holdoutErrorMap(%d,:))',rows(i)), ...
            'Position',[180 top 330 top+30]);
        add_block('built-in/Product',[cellName '/' sq],'Inputs','**','Position',[400 top 445 top+30]);
        add_line(cellName,'V/1',[label '/1'],'autorouting','on');
        add_line(cellName,[label '/1'],[sq '/1'],'autorouting','on');
        add_line(cellName,[label '/1'],[sq '/2'],'autorouting','on');
        add_line(cellName,[sq '/1'],sprintf('Sum/%d',i),'autorouting','on');
    end
    add_block('built-in/Outport',[cellName '/Power'],'Position',[690 60 720 74]);
    add_line(cellName,'Sum/1','Power/1','autorouting','on');
    wire(outer,'V',partials{g},1);
end
total=connect(outer,'Sum squares','Math Operations/Sum',partials,'Inputs',repmat('+',1,nGroup));
mean=unary(outer,'Mean square','Math Operations/Gain',total,'Gain','1/max(1,obs.holdoutCount)');
add(outer,'V2','Ports & Subsystems/Out1');wire(outer,mean,'V2',1);
Simulink.BlockDiagram.arrangeSystem(outer);
wire(model,frame,name,1);
end

function name = constant(model, name, value)
name = add(model,name,'Sources/Constant','Value',value);
end

function name = unary(model, name, path, source, varargin)
name = connect(model,name,path,{source},varargin{:});
end

function name = connect(model, name, path, sources, varargin)
name = add(model,name,path,varargin{:});
for k = 1:numel(sources), wire(model,sources{k},name,k); end
end

function name = add(model, name, path, varargin)
count = numel(find_system(model,'SearchDepth',1,'Type','Block'));
x = 40+145*mod(count,7);
y = 40+75*floor(count/7);
add_block(['simulink/' path],[model '/' name],'Position',[x y x+55 y+30],varargin{:});
end

function line = wire(model, source, target, port)
line = add_line(model,[source '/1'],sprintf('%s/%d',target,port),'autorouting','on');
end
