function build83_afe(root)
% 生成六个单独可打开的标准子系统模型，与三套总图复用相同参考源。
if nargin<1,root=fileparts(fileparts(mfilename('fullpath')));end
addpath(fullfile(root,'AFE_ADC'),fullfile(root,'Parameter'));load_system('simulink');
p=afeConvPara();
for node={'Piezo_CV_AFE','TDM_Switch_Bleed','Carrier_ADC16','CIC_Decim','IIR_Biquad','FastDAC_DEF12'}
    m=node{1};disp(m); assert(~bdIsLoaded(m),'请先关闭同名模型');
    new_system(m);closeIt=onCleanup(@()close_system(m,0));
    Ts=p.Ts;if strcmp(m,'IIR_Biquad'),Ts=Ts*p.R;end
    set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(Ts,17),'SolverType','Fixed-step',...
        'SaveOutput','on','OutputSaveName','yout','SaveFormat','Dataset','ReturnWorkspaceOutputs','on',...
        'StopTime',num2str(3199*Ts,17),'SignalLogging','off','AlgebraicLoopMsg','error');
    afe83_core(m,m,p);
    in=find_system(m,'SearchDepth',1,'BlockType','Inport');
    for k=1:numel(in),set_param(in{k},'SampleTime',num2str(Ts,17));end
    set_param(m,'SimulationCommand','update');
    save_system(m,fullfile(root,'AFE_ADC',[m '.slx']));clear closeIt
end
end
