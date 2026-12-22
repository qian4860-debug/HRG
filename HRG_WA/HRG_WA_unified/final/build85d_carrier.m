function build85d_carrier(select,p)
% 生成第85D号三种全闭环全通 + 槽门控快DAC + 模式精确PRL原生载波图。
% 先确保 FastDAC_DEF12_Gated.slx 存在，所有参数按标量写入模型工作区。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,select=1:3;end
if nargin<2,p=carrier85_params();end
if ~isfile(fullfile(root,'AFE_ADC','FastDAC_DEF12_Gated.slx'))
    build85d_dac_gated();
end
names={'WA85D_Continuous','WA85D_TDM_NonMux','WA85D_TDM_Mux'};
load_system('simulink');
for j=select
    m=names{j};assert(~bdIsLoaded(m),'请先关闭 %s',m);
    pm=p;
    % 模式精确 PRL 群时延前馈：Continuous 1.0帧(0.50)，TDM 0.5帧(0.25)
    if j==1,pm.prl=0.50;else,pm.prl=0.25;end
    new_system(m);c=onCleanup(@()close_system(m,0));t=pm.Ts;
    set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(t,17),...
        'StopTime',num2str(pm.frames*pm.frame*pm.Ts,17),'EnableMultiTasking','off',...
        'AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on','SaveTime','off',...
        'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
        'Description',['第85D号闭环全通+槽门控快DAC+精确PRL原生载波模型：' m]);
    ws=get_param(m,'ModelWorkspace');a=names85(pm);
    for k=fieldnames(a)',assignin(ws,k{1},a.(k{1}));end
    g=plant83Graph(m);
    loop85d(g,pm,j);
    g.finish();
    set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(root,'final',[m '.slx']));
    fprintf('Built %s.slx\n',m);clear c
end
end
