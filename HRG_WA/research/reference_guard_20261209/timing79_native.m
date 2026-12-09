function timing79_native(project,folder,buildOnly)
% 复制76号固定权重观测器，在参考有效线上接入原生隔离逻辑，增加独立速率和方向端口。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    buildOnly (1,1) logical=false
end
prior=fullfile(project,'research','prl_serial_soc_20261208');addpath(prior,'-end')
m='hrg_wa79_native';src='hrg_wa76_native';file=fullfile(folder,[m '.slx']);
assert(~bdIsLoaded(src) && ~bdIsLoaded(m));load_system('simulink')
load_system(fullfile(prior,[src '.slx']));save_system(src,file)
if bdIsLoaded(src),close_system(src,0);end
if ~bdIsLoaded(m),load_system(file);end
g=onCleanup(@()close_system(m,0));ws=get_param(m,'ModelWorkspace');
assignin(ws,'guardMode',0)
iso='Reference_Guard';vote='Direction_Release';
p=[m '/' iso];pending={};
add_block('built-in/Subsystem',p,'Position',[375 675 545 835]);
set_param(p,'Description','模式0固定权重，1首次异常即隔离，2等待超限反号。每425帧更新，门限0.65 mHz。');
% 两个区间都有效才能比较。延迟覆盖一整个参考保持周期，缺点后禁止跨段比较。
cmp='Logic and Bit Operations/Compare To Constant';logic='Logic and Bit Operations/Logical Operator';
sumop='Math Operations/Sum';prod='Math Operations/Product';gain='Math Operations/Gain';
ud='Discrete/Unit Delay';ab='Math Operations/Abs';sw='Signal Routing/Switch';
node('Frequency','built-in/Inport',[25 48 55 62],{},'Port','1')
node('Valid','built-in/Inport',[25 240 55 254],{},'Port','2')
node('Centered','Math Operations/Bias',[100 110 155 145],{'Frequency'},'Bias','-50')
node('Magnitude',ab,[190 110 225 145],{'Centered'})
node('Range',cmp,[265 108 345 147],{'Magnitude'},'relop','<=','const','6')
node('Present',cmp,[130 228 210 266],{'Valid'},'relop','>','const','0.5')
node('Usable',logic,[390 160 435 220],{'Range','Present'},'Operator','AND','Inputs','2')
delay('Past frequency','Frequency',425,[190 35 265 75])
delay('Past validity','Usable',425,[490 232 570 268])
node('Frame',ud,[265 325 315 365],{'Increment'},'SampleTime','1')
node('Increment','Math Operations/Bias',[380 325 435 365],{'Frame'},'Bias','1')
node('Warm',cmp,[490 325 570 365],{'Frame'},'relop','>=','const','1062')
node('History',logic,[635 190 685 265],{'Usable','Past validity','Warm'},'Operator','AND','Inputs','3')
node('Difference',sumop,[495 30 530 80],{'Frequency','Past frequency'},'Inputs','+-')
node('Zero','Sources/Constant',[630 115 670 147],{},'Value','0','SampleTime','1')
node('Delta',sw,[755 42 805 112],{'Difference','History','Zero'},'Criteria','u2 ~= 0')
node('Absolute delta',ab,[870 132 910 170],{'Delta'})
node('Exceeded',cmp,[975 132 1060 170],{'Absolute delta'},'relop','>','const','0.65')
delay('Previous delta','Delta',425,[865 235 950 270])
delay('Previous flag','Exceeded',425,[1095 235 1175 270])
node('Sign product',prod,[1015 310 1050 355],{'Delta','Previous delta'})
node('Reversed',cmp,[1110 310 1180 355],{'Sign product'},'relop','<','const','0')
node('Confirmed',logic,[1240 210 1295 286],{'Exceeded','Previous flag','Reversed'},'Operator','AND','Inputs','3')
% 模式参数属于模型工作区，默认旁路。拒绝参考时仍允许独立I/Q提供频差。
node('Mode','Sources/Constant',[785 505 875 545],{},'Value','guardMode','SampleTime','1')
node('Immediate',cmp,[965 425 1045 465],{'Mode'},'relop','==','const','1')
node('Wait',cmp,[965 545 1045 585],{'Mode'},'relop','==','const','2')
node('Trip now',logic,[1350 395 1400 450],{'Exceeded','Immediate'},'Operator','AND','Inputs','2')
node('Trip later',logic,[1350 510 1400 565],{'Confirmed','Wait'},'Operator','AND','Inputs','2')
node('Isolate',logic,[1480 420 1530 490],{'Trip now','Trip later'},'Operator','OR','Inputs','2')
node('Pass',logic,[1595 540 1640 580],{'Isolate'},'Operator','NOT')
node('Allowed',logic,[1725 570 1780 635],{'Usable','Pass'},'Operator','AND','Inputs','2')
node('As double','Signal Attributes/Data Type Conversion',[1830 585 1900 620],{'Allowed'},'OutDataTypeStr','double')
out('ref_ok','As double',1,1960,600)
out('isolated','Isolate',2,1960,450)
out('step_mHz','Delta',3,1960,82)
out('reversal','Confirmed',4,1960,250)
finish()
delete_line(m,'ref_valid/1','Fisher_Fusion_Guard/5')
wire(m,'ref_valid/1',[iso '/2']);wire(m,'ref_df_mHz/1',[iso '/1']);wire(m,[iso '/1'],'Fisher_Fusion_Guard/5')
% 两条独立斜率链只传递标量。每个窗口使用零阶矩和一阶矩递推，无向量滤波器。
p=[m '/' vote];add_block('built-in/Subsystem',p,'Position',[980 720 1140 870])
set_param(p,'Description','80 ms和480 ms因果拟合，方向沿用冻结门限，0表示当前没有方向输出。')
node('Angle','built-in/Inport',[20 88 50 102],{},'Port','1')
node('Ready','built-in/Inport',[20 518 50 532],{},'Port','2')
slope('Fast',136,40)
slope('Slow',816,280)
node('Disagreement',sumop,[1035 120 1075 180],{'Fast rate','Slow rate'},'Inputs','+-')
node('Absolute spread',ab,[1120 130 1160 170],{'Disagreement'})
node('Agree',cmp,[1225 127 1375 173],{'Absolute spread'},'relop','<=','const','0.08485160462989885')
node('Amplitude',ab,[1120 330 1160 370],{'Slow rate'})
node('Strong',cmp,[1225 328 1375 373],{'Amplitude'},'relop','>','const','0.006774163644984639')
node('Release',logic,[1440 225 1490 305],{'Agree','Strong','Ready'},'Operator','AND','Inputs','3')
node('Polarity','Math Operations/Sign',[1450 70 1490 110],{'Slow rate'})
node('Pending','Sources/Constant',[1450 425 1490 465],{},'Value','0','SampleTime','1')
node('Publish',sw,[1580 215 1630 288],{'Polarity','Release','Pending'},'Criteria','u2 ~= 0')
out('rate80','Fast rate',1,1730,45)
out('rate480','Slow rate',2,1730,475)
out('direction','Publish',3,1730,250)
finish()
wire(m,'Causal_Angle_Comp/1',[vote '/1']);wire(m,'Fisher_Fusion_Guard/2',[vote '/2'])
labels={'ref_isolated','delta_mHz','reversal_confirmed','rate80_mrad_s','rate480_mrad_s','direction'};
for k=1:6
    y=540+70*k;
    add_block('built-in/Outport',[m '/' labels{k}],'Port',num2str(6+k),'Position',[1240 y 1270 y+14]);
    if k<=3,from=[iso '/' num2str(k+1)];else,from=[vote '/' num2str(k-3)];end
    wire(m,from,[labels{k} '/1'])
end
set_param(m,'Description','第79号，六入十二出。模型时间1步对应1/1700秒。guardMode=0固定，1首段隔离，2反号确认。')
save_system(m,file);clear g
load_system(file);g=onCleanup(@()close_system(m,0)); %#ok<NASGU>
[blocks,ports]=audit79(m);
if buildOnly,disp('BUILD79_PASS');return;end
test79(m,project,folder,prior,blocks,ports)

    function slope(prefix,w,y)
        % U是窗口和，T是以当前样本为0的年龄加权和。T[k]=T[k-1]+U[k-1]-w*x[k-w]。
        delay([prefix ' expired'],'Angle',w,[105 y+60 180 y+95])
        node([prefix ' sum'],sumop,[265 y 305 y+70],{'Angle',[prefix ' expired'],[prefix ' last sum']},'Inputs','+-+')
        node([prefix ' last sum'],ud,[380 y+85 440 y+120],{[prefix ' sum']},'SampleTime','1')
        node([prefix ' dropped'],gain,[260 y+155 330 y+190],{[prefix ' expired']},'Gain',num2str(w))
        node([prefix ' moment'],sumop,[530 y+90 570 y+160],{[prefix ' last sum'],[prefix ' dropped'],[prefix ' last moment']},'Inputs','+-+')
        node([prefix ' last moment'],ud,[640 y+150 695 y+185],{[prefix ' moment']},'SampleTime','1')
        node([prefix ' centered'],gain,[530 y 600 y+40],{[prefix ' sum']},'Gain',num2str((w-1)/2))
        node([prefix ' weighted'],sumop,[735 y 775 y+55],{[prefix ' centered'],[prefix ' moment']},'Inputs','+-')
        node([prefix ' rate'],gain,[830 y 965 y+45],{[prefix ' weighted']},'Gain',sprintf('%.17g',1700e3*12/(w*(w*w-1))))
    end
    function delay(name,srcBlock,w,pos)
        node(name,'Discrete/Delay',pos,{srcBlock},'DelayLength',num2str(w),'SampleTime','1','InitialCondition','0')
    end
    function out(name,from,k,x,y)
        node(name,'built-in/Outport',[x y-7 x+30 y+7],{from},'Port',num2str(k))
    end
    function node(name,type,pos,inputs,varargin)
        % 先放置全部原生图元，再连接反馈回路。每根线只有一个标量。
        if ~startsWith(type,'built-in/'),type=['simulink/' type];end
        add_block(type,[p '/' name],'Position',pos,varargin{:})
        for j=1:numel(inputs),pending(end+1,:)={[inputs{j} '/1'],[name '/' num2str(j)]};end
    end
    function finish()
        for j=1:size(pending,1),wire(p,pending{j,1},pending{j,2});end
        pending={};
    end
end

function wire(parent,src,dst)
add_line(parent,src,dst,'autorouting','on')
end

function [blocks,ports]=audit79(m)
% 检查全部子系统和编译后的信号宽度。模型外部的试验数据集只作为各根端口的输入容器。
bl=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
no={'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace','BusCreator', ...
    'BusSelector','BusAssignment','BusToVector','Mux','Demux','Selector','Concatenate','DiscreteFir','VectorConcatenate','Reshape'};
assert(~any(ismember(get_param(bl,'BlockType'),no)) && isempty(find_system(m,'SFBlockType','MATLAB Function')))
assert(numel(find_system(m,'SearchDepth',1,'BlockType','Inport'))==6 && numel(find_system(m,'SearchDepth',1,'BlockType','Outport'))==12)
blocks=numel(bl);ports=0;
feval(m,[],[],[],'compile')
g=onCleanup(@()feval(m,[],[],[],'term'));
for j=1:blocks
    width=get_param(bl{j},'CompiledPortWidths');
    w=[width.Inport(:);width.Outport(:)];
    assert(all(w==1),'Non-scalar signal at %s',bl{j})
    ports=ports+numel(w);
    type=get_param(bl{j},'CompiledPortDataTypes');
    assert(~any(startsWith([type.Inport(:);type.Outport(:)],'Bus:')),'Bus at %s',bl{j})
end
fprintf('Checked %d blocks, %d scalar ports\n',blocks,ports)
end

function test79(m,project,folder,prior,blocks,ports)
% 逐路驱动六个根端口。逐路比较输出，禁止在模型中插入数据拼接或拆分模块。
cal=jsondecode(fileread(fullfile(prior,'timing76_fit.json')));
q=jsondecode(fileread(fullfile(folder,'timing79_cases.json')));
% 每行仅为夹具索引（场景、物理行号、模式）。含历史退步点、盲角、缺点、正负毛刺与阶跃。
plan=[1 5 1;2 8 1;6 1 0;6 1 1;6 3 2;42 3 1;43 2 1;44 2 1;45 5 1;46 2 1; ...
      47 2 1;51 3 1;55 1 0;55 2 1;55 2 2;58 5 1;67 1 1;70 3 2; ...
      83 8 1;111 11 1;144 6 2;154 2 1];
results=[];frames=0;
for k=1:size(plan,1)
    cid=plan(k,1);row=plan(k,2);mode=plan(k,3);
    event=q.cases(cid);source=q.sensors(event.sensor);
    [az,s3,phi,ref,valid,raw,z,d]=load79_case(project,folder,source,event,row);
    [held,ready,bias,ripple,angle,lead,blocked,delta,confirmed,fast,slow,direction]= ...
        split79_estimate(az,s3,phi,ref,valid,raw,cal,mode,z,d);
    n=numel(az);t=(0:n-1)';
    ds=Simulink.SimulationData.Dataset;
    ds=ds.addElement(timeseries(az,t),'az4_rad');
    ds=ds.addElement(timeseries(s3,t),'s3_norm');
    ds=ds.addElement(timeseries(phi,t),'phi2_rad');
    ds=ds.addElement(timeseries(ref,t),'ref_df_mHz');
    ds=ds.addElement(timeseries(valid,t),'ref_valid');
    ds=ds.addElement(timeseries(raw,t),'raw_angle_rad');
    in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(n-1));
    in=in.setVariable('guardMode',mode,'Workspace',m);
    o=sim(in.setExternalInput(ds));
    % 前六项是旧观测器，后六项是保护逻辑、长短窗速率及方向。离散标志必须逐位一致。
    err=[error79(o,1,held) error79(o,2,ready) error79(o,3,bias) error79(o,4,ripple) ...
         error79(o,5,angle) error79(o,6,lead) error79(o,7,blocked) error79(o,8,delta) ...
         error79(o,9,confirmed) error79(o,10,fast) error79(o,11,slow) error79(o,12,direction)];
    fprintf('Native %d, case %d, row %d, mode %d, max rate delta %.3g\n',k,cid,row,mode,max(err(10:11)))
    assert(all(err<=[1e-9 0 1e-12 1e-12 1e-11 1e-12 0 1e-12 0 1e-7 1e-7 0]),'Output mismatch %s',mat2str(err))
    results=[results;struct('case',cid,'row',row,'mode',mode,'kind',event.kind,'errors',err)]; %#ok<AGROW>
    frames=frames+n;
end
fid=fopen(fullfile(folder,'timing79_native.json'),'w','n','UTF-8');assert(fid>=0);
g=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('frames',frames,'blocks',blocks, ...
    'scalar_ports',ports,'cases',results)));
disp('NATIVE79_PASS')
end

function e=error79(o,k,expected)
% 仅在模型外读取单根线。逐样点核对时间顺序、长度与有限值。
signal=o.yout.getElement(k).Values;
actual=double(signal.Data(:));
assert(isequal(size(actual),size(expected)) && all(isfinite(actual)))
assert(isequal(signal.Time(:),(0:numel(actual)-1)'))
e=max(abs(actual-double(expected)));
end
