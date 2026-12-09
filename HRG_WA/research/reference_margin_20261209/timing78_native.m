function timing78_native(project,folder,buildOnly)
% 第78号原生观测链。在76号副本的融合模块内新增参考年龄与方差估计，不改一阶驱动或角纹波。
% 输入为六个标量，最后新增参考方差输出（mHz²）。ageEnable 默认0，工作区置1时才试用降权。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    buildOnly (1,1) logical=false
end
root=fullfile(project,'research');prior=fullfile(root,'prl_serial_soc_20261208');
cal=jsondecode(fileread(fullfile(prior,'timing76_fit.json')));
m='hrg_wa78_native';src='hrg_wa76_native';file=fullfile(folder,[m '.slx']);
assert(~bdIsLoaded(src) && ~bdIsLoaded(m));load_system('simulink');
load_system(fullfile(prior,[src '.slx']));save_system(src,file);
if bdIsLoaded(src),close_system(src,0);end
if ~bdIsLoaded(m),load_system(file);end
g=onCleanup(@()close_system(m,0));ws=get_param(m,'ModelWorkspace');
assignin(ws,'ageEnable',0);assignin(ws,'refVar',cal.sigma_ref_mHz^2);
f=[m '/Fisher_Fusion_Guard'];p=[f '/Reference_age'];
add_block('built-in/Subsystem',p,'Position',[720 540 875 625]);
set_param(p,'Description','差相参考每425帧更新。只在两个有效区间齐备时，按区间中点到当前帧的时间增加方差。');
pending=cell(0,2);
node('Frequency','built-in/Inport',[25 50 55 64],{},'Port','1');
node('Valid','built-in/Inport',[25 248 55 262],{},'Port','2');
% 相邻区间的差分共享一个噪声端点，减去3倍静态方差后才计算漂移项。
delay='Discrete/Delay';sumop='Math Operations/Sum';prod='Math Operations/Product';
cmp='Logic and Bit Operations/Compare To Constant';ud='Discrete/Unit Delay';
node('Last interval',delay,[105 115 170 150],{'Frequency'},'DelayLength','425','SampleTime','1','InitialCondition','50');
node('Last valid',delay,[135 275 210 310],{'Valid'},'DelayLength','425','SampleTime','1','InitialCondition','0');
node('Difference',sumop,[230 50 260 95],{'Frequency','Last interval'},'Inputs','+-');
node('Square',prod,[315 50 345 95],{'Difference','Difference'});
node('Subtract noise','Math Operations/Bias',[390 55 465 90],{'Square'},'Bias','-3*refVar');
node('Positive','Discontinuities/Saturation',[505 55 565 90],{'Subtract noise'},'LowerLimit','0','UpperLimit','inf');
% 帧号从0起。1062帧之前没有两个真实差分区间，前期名义50不能作历史参考。
node('Frame',ud,[45 405 95 440],{'Increment'},'InitialCondition','0','SampleTime','1');
node('Increment','Math Operations/Bias',[145 405 190 440],{'Frame'},'Bias','1');
node('Warm',cmp,[255 410 340 445],{'Frame'},'relop','>=','const','1062');
node('Both valid','Logic and Bit Operations/Logical Operator',[410 245 455 320],{'Valid','Last valid','Warm'},'Operator','AND','Inputs','3');
% 年龄计数初值为 mod(-212,425)，使首次参考端点和每次刷新时归零。
node('Age',ud,[395 555 440 590],{'Wrap'},'InitialCondition','213','SampleTime','1');
node('Next','Math Operations/Bias',[470 650 515 685],{'Age'},'Bias','1');
node('Boundary',cmp,[245 630 315 665],{'Age'},'relop','>=','const','424');
node('Zero','Sources/Constant',[155 535 195 565],{},'Value','0','SampleTime','1');
node('Wrap','Signal Routing/Switch',[345 610 380 670],{'Zero','Boundary','Next'},'Criteria','u2 ~= 0');
node('Intervals','Math Operations/Gain',[500 530 555 565],{'Age'},'Gain','1/425');
node('Midpoint','Math Operations/Bias',[605 530 660 565],{'Intervals'},'Bias','0.5');
node('Age squared',prod,[710 490 745 535],{'Midpoint','Midpoint'});
node('Extra variance',prod,[790 120 825 165],{'Positive','Age squared'});
node('History gate','Signal Routing/Switch',[865 235 910 305],{'Extra variance','Both valid','Zero'},'Criteria','u2 ~= 0');
node('Enable','Math Operations/Gain',[950 255 1025 290],{'History gate'},'Gain','ageEnable');
node('Variance floor','Math Operations/Bias',[1075 255 1150 290],{'Enable'},'Bias','refVar');
node('Variance','built-in/Outport',[1200 263 1230 277],{'Variance floor'},'Port','1');
for k=1:size(pending,1),add_line(p,pending{k,1},pending{k,2},'autorouting','on');end
% Jref由固定常量改为方差倒数，原始有效门、新息门与816帧保护窗均保持。
delete_line(f,'JRefVal/1','JRef/1');delete_block([f '/JRefVal']);
add_block('simulink/Math Operations/Product',[f '/Reference information'],'Inputs','*/','Position',[1030 505 1070 550]);
add_block('built-in/Outport',[f '/Reference variance'],'Port','3','Position',[2265 580 2295 594]);
add_block('built-in/Outport',[m '/ref_var_mHz2'],'Port','7','Position',[1540 745 1570 759]);
wire(f,'RefSafe/1','Reference_age/1');wire(f,'RefRawOk/1','Reference_age/2');
wire(f,'One/1','Reference information/1');wire(f,'Reference_age/1','Reference information/2');
wire(f,'Reference information/1','JRef/1');wire(f,'Reference_age/1','Reference variance/1');
wire(m,'Fisher_Fusion_Guard/3','ref_var_mHz2/1');
set_param(m,'Description','第78号六入七出。默认按76号固定权重回放，ageEnable=1启用候选。仅原生标量模块。');
save_system(m,file);clear g
load_system(file);g=onCleanup(@()close_system(m,0)); %#ok<NASGU>
bl=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
no={'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace','BusCreator', ...
    'BusSelector','BusAssignment','BusToVector','Mux','Demux','Selector','Concatenate','DiscreteFir'};
assert(~any(ismember(get_param(bl,'BlockType'),no)) && isempty(find_system(m,'SFBlockType','MATLAB Function')));
assert(numel(find_system(m,'SearchDepth',1,'BlockType','Inport'))==6 && numel(find_system(m,'SearchDepth',1,'BlockType','Outport'))==7);
if buildOnly
    set_param(m,'SimulationCommand','update');disp('BUILD78_PASS');return
end
sensors=jsondecode(fileread(fullfile(folder,'timing78_sensor.json')));
names={'az4_rad','s3_norm','phi2_rad','ref_df_mHz','ref_valid','raw_angle_rad'};
% 每条重新启动，覆盖旧失分、新角、缺测、无参考、盲角跳变和一阶原基线。
cases={1,2,'clean',1;2,8,'clean',1;3,4,'clean',0;4,8,'clean',1;5,11,'clean',1; ...
       6,2,'gap',1;7,6,'jump',1;8,4,'absent',1;9,7,'jump',1;10,9,'gap',1;11,12,'clean',0;12,11,'clean',1};
% 额外核对历史退步轨迹，以及第二种子反向漂移中9.375°的静止误发与反向判决。
cases=[cases;{1,5,'clean',1;12,1,'jump',1;12,3,'jump',1}];
results=[];frames=0;
for k=1:size(cases,1)
    s=sensors(cases{k,1});j=cases{k,2};source=cases{k,3};age=cases{k,4};
    [x,rf,valid,raw,meta]=load78_case(project,folder,s,j,source);
    n=meta.frames;t=(0:n-1)';ds=Simulink.SimulationData.Dataset;
    [held,ok,b,r,a,lead,var]=split78_estimate(x(:,1),x(:,2),x(:,3),rf,valid,raw,cal,true,1.2,logical(age));
    data=[x rf valid raw];
    for u=1:6,ds=ds.addElement(timeseries(data(:,u),t),names{u});end
    in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(n-1));
    in=in.setVariable('ageEnable',age,'Workspace',m);o=sim(in.setExternalInput(ds));
    y=zeros(n,7);
    for u=1:7,y(:,u)=double(o.yout.getElement(u).Values.Data(:));end
    err=max(abs(y-[held ok b r a lead var]),[],1);
    disp(err);assert(err(2)==0 && all(err<[1e-9 1 1e-12 1e-12 1e-11 1e-12 1e-12]));
    results=[results;struct('dataset',s.dataset,'row',j,'source',source,'age',age,'errors',err)]; %#ok<AGROW>
    frames=frames+n;
end
fid=fopen(fullfile(folder,'timing78_native.json'),'w','n','UTF-8');assert(fid>=0);
c=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('frames',frames,'blocks',numel(bl),'cases',results)));
disp('NATIVE78_PASS');

    function node(label,kind,pos,inputs,varargin)
        % 先放图元、后连线，允许显式延迟反馈。
        if ~startsWith(kind,'built-in/'),kind=['simulink/' kind];end
        add_block(kind,[p '/' label],'Position',pos,varargin{:});
        for v=1:numel(inputs),pending(end+1,:)={[inputs{v} '/1'],[label '/' num2str(v)]};end
    end
end
function wire(parent,src,dst)
add_line(parent,src,dst,'autorouting','on');
end
