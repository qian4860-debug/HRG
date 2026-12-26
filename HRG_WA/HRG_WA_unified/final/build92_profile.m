function build92_profile()
% 独立原生资格图。根级 10 条标量输入、2 条标量输出。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA92_Profile';assert(~bdIsLoaded(m));new_system(m);
shut=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','1',...
    'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
    'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','第92号单表复核，依据独立正反序、同步轴差、幅值及温度见证生成资格位和拒绝掩码');
g=plant83Graph(m);qual92_graph(g);g.finish();
% 每拍代表一张独立工单，禁止在两个工单之间线性插值。
ports=find_system(m,'SearchDepth',1,'BlockType','Inport');
for j=1:numel(ports),set_param(ports{j},'SampleTime','1','Interpolate','off');end
set_param(m,'SimulationCommand','update');save_system(m,fullfile(root,'final',[m '.slx']));
end
