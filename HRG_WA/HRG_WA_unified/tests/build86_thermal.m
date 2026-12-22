function build86_thermal(modes)
% 默认构建三种电路的帧率热观测和独立 ADC 时钟全通支路。
if nargin<1,modes=1:3;end
root=fileparts(fileparts(mfilename('fullpath')));
tag={'Continuous','TDM_NonMux','TDM_Mux'};
load_system('simulink');
for j=[modes 4]
    if j==4
        m='WA86_AllPass';fs=5440000;folder='drive';
    else
        m=['WA86_Thermal_' tag{j}];fs=1700;folder='readout';
    end
    assert(~bdIsLoaded(m));new_system(m);guard=onCleanup(@()close_system(m,0));
    set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(1/fs,17),...
        'StopTime',num2str(ceil(fs/200)/fs,17),'SaveFormat','Dataset',...
        'ReturnWorkspaceOutputs','on','SaveOutput','on','OutputSaveName','yout');
    g=plant83Graph(m);
    if j==4,allpass86_graph(g,fs);else,thermo86_graph(g,j);end
    for s=find_system(m,'SearchDepth',1,'BlockType','Inport')'
        set_param(s{1},'SampleTime',num2str(1/fs,17),'Interpolate','off');
    end
    g.finish();set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(root,folder,[m '.slx']));clear guard
end
end
