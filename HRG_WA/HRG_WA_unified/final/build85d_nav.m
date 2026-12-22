function build85d_nav(project,modes,fitpath)
% 构建第85D号完整原生整机导航闭环模型 WA85D_Nav_{Continuous,TDM_NonMux,TDM_Mux}.slx：
% - Carrier : WA85D_* (槽门控FastDAC_DEF12_Gated + 闭环-24 deg一阶全通 + 双源内生测温/Q + 精确PRL)
% - Bridge  : bridge85d (15项全温全Q零偏/标度补偿 + C/V导频第二旁证 + 内生共模第三正交旁证W3 + 全温全Q发布门)
% - Guard   : WA_Guard_Nav86B (伸缩累积相位 + 首包审慎保持 + 双层共同失效防护 + 全温15000 mHz共模量程)
% 全图严格纯标量、零总线、零ModelReference、零黑盒脚本块。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,modes=1:3;end
if nargin<3,fitpath=fullfile(root,'tests','fit85d.json');end
fits=jsondecode(fileread(fitpath));p=carrier85_params();T=p.Ts*p.frame;
names={'Continuous','TDM_NonMux','TDM_Mux'};nav='WA_Guard_Nav86B';
q=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
ref=jsondecode(fileread(fullfile(project,'HRG_WA_unified','tests','fit85.json')));
assert(~bdIsLoaded(nav));load_system(which([nav '.slx']));guard=onCleanup(@()close_system(nav,0)); %#ok<NASGU>

for mode=modes
    m=['WA85D_Nav_' names{mode}];src=['WA85D_' names{mode}];
    assert(~bdIsLoaded(m) && ~bdIsLoaded(src));
    load_system(fullfile(root,'final',[src '.slx']));done=onCleanup(@()close_system(src,0));
    new_system(m);shut=onCleanup(@()close_system(m,0));g=plant83Graph(m);
    set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),'StopTime','2',...
        'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
        'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
        'Description',['第85D号全温全Q闭环全通与86B三源防护整机模型：' m]);
    ws=get_param(m,'ModelWorkspace');
    embed85d(g,src,'Carrier');embed85d(g,nav,'Guard');
    assignin(ws,'preferIQ',0);assignin(ws,'zThr',q.D(2));assignin(ws,'dThr',q.Z(2,1));
    assignin(ws,'witnessBudget86',1.3);assignin(ws,'witnessPhaseBudget86',1.3);
    assignin(ws,'w3Budget86',1.5);assignin(ws,'freeze86',0);
    adapt85d([m '/Guard']);g.sizeports('Guard');

    % 将 Guard 内部所有 SampleTime='1' 更新为物理帧周期 T=1/1700 s
    b=find_system([m '/Guard'],'Type','Block','SampleTime','1');
    for j=1:numel(b),set_param(b{j},'SampleTime',num2str(T,17));end

    % 连接 Bridge (11路标量输入来自 Carrier)
    g.sub('Bridge',@bridge85d,fits(mode),ref(mode).fit(5));
    g.link('Bridge','Carrier/7','Carrier/6','Carrier/8','Carrier/19','Carrier/15',...
        'Carrier/21','Carrier/22','Carrier/23','Carrier/24','Carrier/25','Carrier/27');

    % Guard 27路输入：1..17(基础) + 18..22(W2导频旁证) + 23..26(W3内生正交旁证) + 27(within_calibration)
    gLinks={...
        'Bridge/1','Bridge/2','Bridge/3','Bridge/4','Bridge/5','Bridge/6',...
        'Bridge/7','Bridge/8','Bridge/9','Bridge/10','Bridge/11',...
        'Bridge/12','Bridge/13','Bridge/14','Bridge/15','Bridge/16','Bridge/17',...
        'Bridge/21','Bridge/22','Bridge/10','Bridge/23','Bridge/24',...
        'Bridge/25','Bridge/26','Bridge/10','Bridge/27',...
        'Bridge/20'};
    g.link('Guard',gLinks{:});

    % 顶层输出：28路 Carrier + 21路核心 Guard/86B + 6路 Bridge = 55路标量输出
    cNames=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');
    to=arrayfun(@(j)sprintf('Carrier/%d',j),1:28,'UniformOutput',false);
    gTargets=[1:12 15 26 27 32 33 37:42];
    gNames=strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold');
    for j=1:44
        key=sprintf('Guard/%d',j);
        if ismember(j,gTargets),to{end+1}=key; %#ok<AGROW>
        else,g.op('Terminator',['Debug' num2str(j)],{key});end
    end
    bExtra={'Bridge/18','Bridge/19','Bridge/13','Bridge/12','Bridge/20','Bridge/21','Bridge/25'};
    bNames=strsplit('bias probeCode cmValid common domain witnessCV witnessW3');
    g.output([cNames gNames bNames],[to bExtra]);
    arrange85d(m);
    set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(root,'final',[m '.slx']));
    fprintf('Integrated %s.slx\n',m);clear shut done
end
end

function embed85d(g,model,name)
src=get_param(model,'ModelWorkspace');dst=get_param(g.s,'ModelWorkspace');
for v=whos(src)'
    val=getVariable(src,v.name);assert(isscalar(val));
    assert(~hasVariable(dst,v.name) || isequal(getVariable(dst,v.name),val),'静态标量重名 %s',v.name);
    assignin(dst,v.name,val);
end
g.block('SubSystem',name);Simulink.BlockDiagram.copyContentsToSubsystem(model,[g.s '/' name]);g.sizeports(name);
end

function adapt85d(s)
% 1. 线性温漂活动度适应 + 扩宽全温(-40..+85 C)共模量程 900 -> 15000 mHz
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
% 2. 移除旧 Harmonics/Angle 重复角偏置扣除，直接连接 raw_angle_rad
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
% 3. 增加第27号输入口 within_calibration，接入 Tensor/3 门控 Epoch 与 Direction
add_block('built-in/Inport',[s '/within_calibration'],'Port','27','PortDimensions','1','Position',[1920 1260 1955 1274]);
add_block('built-in/Logic',[s '/InRange'],'Operator','AND','Inputs','2','Position',[2190 1220 2250 1260]);
add_line(s,'within_calibration/1','InRange/1','autorouting','on');
add_line(s,'Tensor/3','InRange/2','autorouting','on');
for q={'Epoch/4','Direction/3'}
    delete_line(s,'Tensor/3',q{1});add_line(s,'InRange/1',q{1},'autorouting','on');
end
end

function arrange85d(m)
set_param([m '/Carrier'],'Position',[40 60 260 940]);
set_param([m '/Bridge'],'Position',[540 120 770 1040]);
set_param([m '/Guard'],'Position',[1080 40 1340 1280]);
Simulink.BlockDiagram.arrangeSystem(m,'FullLayout','true');
set_param(m,'ZoomFactor','FitSystem');
end
