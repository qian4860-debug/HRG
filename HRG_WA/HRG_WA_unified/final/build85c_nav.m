function build85c_nav(project,modes,fitpath)
% 把已签出的载波环和第84C读出复制为普通原生子系统。顶层无模型引用和总线。
% 载波每3200拍产生一次观测。导航只旁路读取，不得用方位估计锁定自由进动。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,modes=1:3;end
if nargin<3,fitpath=fullfile(root,'tests','fit85c.json');end
fits=jsondecode(fileread(fitpath));p=carrier85_params();T=p.Ts*p.frame;
names={'Continuous','TDM_NonMux','TDM_Mux'};nav='WA_Guard_Nav84C';
q=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
assert(~bdIsLoaded(nav));load_system(which([nav '.slx']));guard=onCleanup(@() close_system(nav,0));
for mode=modes
    m=['WA85C_Nav_' names{mode}];src=['WA85B_' names{mode}];
    assert(~bdIsLoaded(m) && ~bdIsLoaded(src));
    load_system(fullfile(project,'HRG_WA_unified','final',[src '.slx']));done=onCleanup(@()close_system(src,0));
    new_system(m);shut=onCleanup(@()close_system(m,0));g=plant83Graph(m);
    set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),'StopTime','2',...
        'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
        'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
    ws=get_param(m,'ModelWorkspace');
    embed(g,src,'Carrier');embed(g,nav,'Guard');
    assignin(ws,'preferIQ',0);assignin(ws,'zThr',q.D(2));assignin(ws,'dThr',q.Z(2,1));
    assignin(ws,'witnessBudget86',1.3);assignin(ws,'freeze86',0);adapt([m '/Guard']);attach86_bound([m '/Guard'],T);g.sizeports('Guard');
    % 使用85号独立零速标定的正交量比例，仅供参考频差鉴别，不参与零偏积分。
    ref=jsondecode(fileread(fullfile(project,'HRG_WA_unified','tests','fit85.json')));
    % 旧图时间基为一帧，显式采样期改成物理帧周期，帧计数及所有延迟长度保持不变。
    b=find_system([m '/Guard'],'Type','Block','SampleTime','1');
    for j=1:numel(b),set_param(b{j},'SampleTime',num2str(T,17));end
    % 在常规航向读出之前应用固定联合标度，将先验温度或运动标签隔离在传感器侧。
    g.sub('Bridge',@bridge85c,fits(mode),ref(mode).fit(5));
    g.sub('Thermal',@thermo86_graph,mode);
    g.link('Thermal','Carrier/8','Carrier/7','Carrier/6','Carrier/5');
    g.link('Bridge','Carrier/7','Carrier/6','Carrier/8','Carrier/19','Carrier/15','Carrier/21');
    links=arrayfun(@(j)sprintf('Bridge/%d',j),[1:17 20 21 22 10 23],'UniformOutput',false);
    g.sub('Q_support',@qSupport);g.link('Q_support','Bridge/20','Thermal/2','Thermal/4');
    links{18}='Q_support/1';g.link('Guard',links{:});
    dst=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A gain lag valid');
    to=arrayfun(@(j)sprintf('Carrier/%d',j),1:21,'UniformOutput',false);
    keys={'df','ready','angle_corr','rate80','rate480','refUsed','angleValid','dirValid','epoch','angle_rad',...
        'direction','accepted','eventCode','bound_rad','blank','cmHealthy','cmReason'};
    targets=[1:12 15 26 27 32 33];
    for j=1:36
        key=sprintf('Guard/%d',j);
        if ismember(j,targets),to{end+1}=key; %#ok<AGROW>
        else,g.op('Terminator',['Debug' num2str(j)],{key});end
    end
    further=[arrayfun(@(j)sprintf('Thermal/%d',j),1:7,'UniformOutput',false),...
        {'Guard/37','Guard/38','Guard/39','Guard/40','Bridge/21'}];
    extra=strsplit('temp86 q86 common86 thermalOK ap86 uE86 phase86 U86 boundOK residual86 reason86 witness86');
    g.output([dst keys {'bias','probeCode','cmValid','common','domain'} extra],...
        [to {'Bridge/18','Bridge/19','Bridge/13','Bridge/12','Q_support/1'} further]);arrange(m);
    set_param(m,'SimulationCommand','update');save_system(m,fullfile(root,'final',[m '.slx']));
    fprintf('Integrated %s\n',m);clear shut done
end
end

function qSupport(g)
% 老化工况不复用标称 Q 的零偏系数。此门仅约束发布，不能悄悄修改诊断角或共模证据。
g.input({'in_range','Q_est','settled'});
g.constant('Nominal',30000);g.constant('Tolerance',375);
g.sum('Offset','+-','Q_est','Nominal');g.op('Abs','Magnitude',{'Offset'});
g.op('RelationalOperator','Covered',{'Magnitude','Tolerance'},'Operator','<=');
g.op('DataTypeConversion','Ready',{'settled'},'OutDataTypeStr','boolean');
g.op('Logic','Qualified',{'in_range','Covered','Ready'},'Operator','AND','Inputs','3');
g.output({'supported'},{'Qualified'});
end

function bridge85c(g,fit,scale)
% 运动标度只作用在扣除零偏后的角增量。独立证据来自导频幅比，不使用内生测温的相位。
bridge85b(g,fit.coeff,scale);
delete_line(g.s,'Dynamics/1','raw_rad/1');
g.gain('InverseScale','Dynamics/1',1/fit.gain);g.wire('InverseScale','raw_rad');
g.op('DataTypeConversion','Qualified',{'Pass'},'OutDataTypeStr','double');
% 每个端点需满足独立标定误差界 0.65 mHz。差分保守相加；未获台架证书时设为负值。
g.block('Constant','DeltaBudget','Value','witnessBudget86');
for j=1:3
    names={'aux_mHz','aux_valid','budget_mHz'};from={'Witness/1','Qualified','DeltaBudget'};
    g.block('Outport',names{j},'Port',num2str(20+j));g.wire(from{j},names{j});
end
end

function embed(g,model,name)
src=get_param(model,'ModelWorkspace');dst=get_param(g.s,'ModelWorkspace');
for v=whos(src)'
    val=getVariable(src,v.name);assert(isscalar(val));
    assert(~hasVariable(dst,v.name) || isequal(getVariable(dst,v.name),val),'静态标量重名 %s',v.name);
    assignin(dst,v.name,val);
end
g.block('SubSystem',name);Simulink.BlockDiagram.copyContentsToSubsystem(model,[g.s '/' name]);g.sizeports(name);
end

function adapt(s)
% 用同一探针许可后的相邻两段斜率识别线性温漂，保留原失效、回读和超范围检查。
qualify85b([s '/Health']);
% 去掉旧角偏置和两倍相位纹波，避免同一误差重复扣除。保留接收、双锚点、频差审核、历元和方向票。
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
add_block('built-in/Inport',[s '/within_calibration'],'Port','18','PortDimensions','1','Position',[1920 1230 1955 1244]);
add_block('built-in/Logic',[s '/InRange'],'Operator','AND','Inputs','2','Position',[2190 1200 2250 1240]);
add_line(s,'within_calibration/1','InRange/1','autorouting','on');
add_line(s,'Tensor/3','InRange/2','autorouting','on');
for q={'Epoch/4','Direction/3'}
    delete_line(s,'Tensor/3',q{1});add_line(s,'InRange/1',q{1},'autorouting','on');
end
end

function arrange(m)
set_param([m '/Carrier'],'Position',[38 80 248 810]);
set_param([m '/Bridge'],'Position',[573 135 780 925]);
set_param([m '/Guard'],'Position',[1085 35 1320 1250]);
set_param([m '/Thermal'],'Position',[573 1035 780 1250]);
set_param([m '/Q_support'],'Position',[824 926 977 1004]);
for label={'Carrier','Guard','Bridge','Thermal','Q_support'}
    k=get_param([m '/' label{1}],'PortHandles');
    for j=1:numel(k.Outport)
        h=k.Outport(j);p=get_param(h,'Position');l=get_param(h,'Line');targets=get_param(l,'DstBlockHandle');
        for d=targets(:)'
            type=get_param(d,'BlockType');if ~ismember(type,{'Outport','Terminator'}),continue;end
            left=p(1)+105;if strcmp(type,'Terminator'),left=p(1)+37;end
            set_param(d,'ShowName','off');
            if (strcmp(label{1},'Carrier') && ismember(j,[5 6 7 8 15 19 21])) || (strcmp(label{1},'Bridge') && ismember(j,[12 13 21])) || strcmp(label{1},'Q_support')
                set_param(d,'Position',[p(1)+39 p(2)-23 p(1)+75 p(2)-9]);
            else
                set_param(d,'Position',[left p(2)-7 left+36 p(2)+7]);
            end
        end
    end
end
Simulink.BlockDiagram.routeLine(find_system(m,'SearchDepth',1,'FindAll','on','Type','Line'));set_param(m,'ZoomFactor','FitSystem');
end
