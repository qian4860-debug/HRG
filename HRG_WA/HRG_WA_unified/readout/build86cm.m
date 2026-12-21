function build86cm()
% 保存两个可独立复验的标量模型。试验台带故障位置选择，监测器只读实测采样。
folder=fileparts(mfilename('fullpath'));load_system('simulink');
T=1/1700;
for model={'WA86_ProbeBench','WA86_Upstream'}
    m=model{1};assert(~bdIsLoaded(m));new_system(m);
    c=onCleanup(@()close_system(m,0));
    set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(T,17),...
        'StopTime','2','EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
        'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
    g=plant83Graph(m);
    if strcmp(m,'WA86_ProbeBench')
        assignin(get_param(m,'ModelWorkspace'),'freeze86',0);
        bridge86cm(g,T,true,'freeze86');
    else
        g.input({'positive_mHz','negative_mHz','bypass_mHz','packet'});
        g.sub('Supervisor',@pilot86cm,T);g.link('Supervisor','packet');
        g.sub('Monitor',@monitor86cm,T,true);
        g.link('Monitor','positive_mHz','negative_mHz','bypass_mHz','Supervisor/1','packet');
        g.output({'mean_mHz','valid','reason','pilotError','witnessError','expected'},...
            {'Monitor/1','Monitor/2','Monitor/3','Monitor/4','Monitor/5','Supervisor/1'});
    end
    for f=find_system(m,'SearchDepth',1,'BlockType','Inport')'
        set_param(f{1},'SampleTime',num2str(T,17),'Interpolate','off');
    end
    g.finish();set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(folder,[m '.slx']));clear c
end
end
