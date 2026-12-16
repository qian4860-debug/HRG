function build_wa83_plant(select,p)
% 重建独立五电极表头及三种数字闭环。无掩模回调，无工作区信号源。
root=fileparts(fileparts(mfilename('fullpath')));
addpath(fullfile(root,'Parameter'),fullfile(root,'Heading'),fullfile(root,'AFE_ADC'));
if nargin<1,select=0:3;end
if nargin<2,p=piezoHeadPara();end
load_system('simulink');
names={'Piezo5E_Plant','WA_DigitalGyro_Continuous','WA_DigitalGyro_TDM_NonMux','WA_DigitalGyro_TDM_Mux'};
for k=select
    m=names{k+1};folder='final';if k==0,folder='Heading';end
    if bdIsLoaded(m),error('Close %s before rebuilding.',m);end
    new_system(m);c=onCleanup(@()close_system(m,0));
    set_param(m,'SolverType','Fixed-step','Solver','ode14x','FixedStep',num2str(p.Ts/p.stepDiv,17),...
        'StopTime',num2str(p.frames*p.frame*p.Ts,17),'ExtrapolationOrder','4',...
        'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
        'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
    g=plant83Graph(m);
    if k==0,plant83_head(g,p);else,plant83_loop(g,p,k);end
    if k==0,g.finish();else,afe83_layout(m);end
    set_param(m,'SimulationCommand','update');save_system(m,fullfile(root,folder,[m '.slx']));
    fprintf('Built %s\n',m);clear c
end
end
