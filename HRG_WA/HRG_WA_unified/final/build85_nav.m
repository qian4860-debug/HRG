function build85_nav(project,modes,fitpath)
% 把已签出的载波环和第84C读出复制为普通原生子系统。顶层无模型引用和总线。
% 载波每3200拍产生一次观测。导航只旁路读取，不得用方位估计锁定自由进动。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,modes=1:3;end
if nargin<3,fitpath=fullfile(root,'tests','fit85.json');end
fits=jsondecode(fileread(fitpath));p=carrier85_params();T=p.Ts*p.frame;
names={'Continuous','TDM_NonMux','TDM_Mux'};nav='WA_Guard_Nav84C';
q=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
assert(~bdIsLoaded(nav));load_system(which([nav '.slx']));guard=onCleanup(@() close_system(nav,0));
for mode=modes
    m=['WA85_Nav_' names{mode}];src=['WA85_' names{mode}];
    assert(~bdIsLoaded(m) && ~bdIsLoaded(src));
    load_system(fullfile(root,'final',[src '.slx']));done=onCleanup(@()close_system(src,0));
    new_system(m);shut=onCleanup(@()close_system(m,0));g=plant83Graph(m);
    set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),'StopTime','2',...
        'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
        'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
    ws=get_param(m,'ModelWorkspace');
    embed(g,src,'Carrier');embed(g,nav,'Guard');
    assignin(ws,'preferIQ',0);assignin(ws,'zThr',q.D(2));assignin(ws,'dThr',q.Z(2,1));
    for j=1:5,assignin(ws,['bias85_' num2str(j)],fits(mode).fit(j));end
    % 旧图时间基为一帧，显式采样期改成物理帧周期，帧计数及所有延迟长度保持不变。
    b=find_system([m '/Guard'],'Type','Block','SampleTime','1');
    for j=1:numel(b),set_param(b{j},'SampleTime',num2str(T,17));end
    g.sub('Bridge',@bridge85);g.link('Bridge','Carrier/7','Carrier/6','Carrier/8');
    links=arrayfun(@(i)sprintf('Bridge/%d',i),1:17,'UniformOutput',false);g.link('Guard',links{:});
    % 只把实际观测与发布诊断送慢速标量端口，不把电极状态作为估计依据。
    dst={'energy','s3_raw','azimuth','phase2','lead','clips','temp_C'};
    ids=[5 6 7 8 9 14 15];to=cell(size(ids));
    for j=1:18
        srcPin=sprintf('Carrier/%d',j);
        if ismember(j,ids),to{find(j==ids,1)}=srcPin;
        else,g.op('Terminator',['Scope' num2str(j)],{srcPin});end
    end
    keys={'df','ready','angle_corr','rate80','rate480','refUsed','angleValid','dirValid','epoch','angle_rad',...
        'direction','accepted','eventCode','bound_rad','blank','cmHealthy','cmReason'};
    targets=[1:12 15 26 27 32 33];
    for j=1:36
        key=sprintf('Guard/%d',j);
        if ismember(j,targets),to{end+1}=key; %#ok<AGROW>
        else,g.op('Terminator',['Debug' num2str(j)],{key});end
    end
    g.output([dst keys],to);arrange(m);
    set_param(m,'SimulationCommand','update');save_system(m,fullfile(root,'final',[m '.slx']));
    fprintf('Integrated %s\n',m);clear shut done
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

function arrange(m)
set_param([m '/Carrier'],'Position',[40 95 280 815]);
set_param([m '/Bridge'],'Position',[601 100 835 810]);
set_param([m '/Guard'],'Position',[1040 62 1280 890]);
for label={'Carrier','Guard'}
    k=get_param([m '/' label{1}],'PortHandles');
    for j=1:numel(k.Outport)
        h=k.Outport(j);p=get_param(h,'Position');l=get_param(h,'Line');targets=get_param(l,'DstBlockHandle');
        for d=targets(:)'
            type=get_param(d,'BlockType');if ~ismember(type,{'Outport','Terminator'}),continue;end
            left=p(1)+110;if strcmp(type,'Terminator'),left=p(1)+37;set_param(d,'ShowName','off');end
            if strcmp(type,'Outport'),set_param(d,'ShowName','off');end
            if strcmp(label{1},'Carrier') && ismember(j,[6 7 8])
                set_param(d,'Position',[p(1)+36 p(2)-32 p(1)+75 p(2)-18],'NamePlacement','alternate');
            else
                set_param(d,'Position',[left p(2)-7 left+36 p(2)+7]);
            end
        end
    end
end
Simulink.BlockDiagram.routeLine(find_system(m,'SearchDepth',1,'FindAll','on','Type','Line'));set_param(m,'ZoomFactor','FitSystem');
end
