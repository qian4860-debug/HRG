function build83_channels()
% 第 83 号。复制连续双通道闭环的四个原生子图，保留内部布局与块参数。
% 仅把继承输入时钟明确为独立仿真时钟。温度与频差取样用于隔离检查静态刚度映射。
root=fileparts(fileparts(mfilename('fullpath')));
old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
addpath(fullfile(root,'Parameter'));
a=afeConvPara(); p=piezoHeadPara(); assert(a.fs==p.fs);
base='WA_DigitalGyro_Continuous';
assert(~bdIsLoaded(base),'请先关闭连续整机模型');
load_system(fullfile(root,'final',[base '.slx']));
source=onCleanup(@()close_system(base,0)); %#ok<NASGU>
% 目录、文件名、整机内相对路径、各输入相对 ADC 时钟的分频值、物理约定。
list={
    'drive','PRL_Drive','Modulate_DAC',[a.R a.R a.R a.R 1 1 1],...
        '归一化能量与正交控制量，经正弦和余弦调制、D-EF12 两路 DAC 后输出 X、Y 电压。';
    'sense','PRL_Demod','PRL_demod',ones(1,5),...
        '两路 ADC 电压乘独立正余弦参考，在有效拍解调，经 CIC、IIR 和滑窗输出归一化四路 I/Q。';
    'orthogonal','PRL_EnergyQuad','Energy_Quadrature',a.R*ones(1,4),...
        '由归一化 I/Q 计算能量和有符号正交误差，输出四个控制分量。';
    'tempcomp','ThermalAxes','Piezo5E_Plant/Modes/ThermalAxes',[1 1],...
        '温度摄氏度和频差 Hz 映射到归一化刚度。输出 xx、yy 和负交叉项，单位每秒。'};
for k=1:size(list,1)
    folder=fullfile(root,list{k,1});m=list{k,2};src=[base '/' list{k,3}];rates=list{k,4};
    if ~isfolder(folder),mkdir(folder);end
    assert(~bdIsLoaded(m),'请先关闭 %s',m);
    new_system(m); guard=onCleanup(@()close_system(m,0));
    Simulink.SubSystem.copyContentsToBlockDiagram(src,m);
    set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete',...
        'FixedStep',num2str(min(rates)*p.Ts,17),'EnableMultiTasking','off',...
        'StopTime',num2str((2*p.frame-min(rates))*p.Ts,17),...
        'SaveOutput','on','OutputSaveName','yout','SaveFormat','Dataset',...
        'ReturnWorkspaceOutputs','on','AlgebraicLoopMsg','error',...
        'Description',[list{k,5} newline '来源 ' src],'ZoomFactor','FitSystem');
    names=find_system(m,'SearchDepth',1,'BlockType','Inport');assert(numel(names)==numel(rates));
    for i=1:numel(names)
        j=str2double(get_param(names{i},'Port'));
        set_param(names{i},'SampleTime',num2str(rates(j)*p.Ts,17),'PortDimensions','1','Interpolate','off');
    end
    set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(folder,[m '.slx']));fprintf('Built %s\n',m);clear guard
end
end
