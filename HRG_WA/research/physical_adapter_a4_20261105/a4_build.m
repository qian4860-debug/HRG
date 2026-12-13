function mdl=a4_build(p,c,z)
% A4 显式标量闭环。模块间仅传递 AFE 电压、ADC 码值/截幅和 DAC 电压。
% 状态及诊断按物理意义逐口记录，真值不进入控制支路。
root=fileparts(mfilename('fullpath'));mdl='hrg_wa_a4_physical_adapter';
assert(~bdIsLoaded(mdl),'请先关闭已打开的 A4 模型。');
load_system('simulink');new_system(mdl);mw=get_param(mdl,'ModelWorkspace');
assignin(mw,'p',p);assignin(mw,'c',c);assignin(mw,'z',z);
set_param(mdl,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep','p.Ts',...
    'StopTime','p.duration','ReturnWorkspaceOutputs','on',...
    'Description','A4 合成标定与压电闭环。原 D0 整数路径进入控制，真值只记录。',...
    'InitFcn','addpath(fileparts(fileparts(get_param(bdroot,''FileName'')))); a4_setup; addpath(fileparts(fileparts(get_param(bdroot,''FileName''))));');
% 输出端编号对应历史逐拍评分的列序，信号在线运行时始终是标量。
plant={'Qx','Qy','Vx','Vy','DriveX','DriveY','SenseX','SenseY','AmpX','AmpY','AfeX','AfeY','Omega','Angle'};
adc={'AdcX','AdcY','ClipX','ClipY'}; dac={'DacX','DacY'};
diag={'Ix','Iy','Qx','Qy','Freq','Energy','Linearity','Valid','Id','First','End','Center','Available',...
    'Saturation','ADCclip','Virtual','Age','DACclip','RawIx','RawIy','RawQx','RawQy','RawValid'};
stage(mdl,'PiezoHead','a4_plant_sfun','p,z',dac,plant,[11 12],...
    [220 100 480 250],'right','plant');
stage(mdl,'ADC','a4_adc_sfun','p,z',{'AfeX','AfeY'},adc,1:4,...
    [720 85 940 265],'right','adc');
stage(mdl,'Control_D0','a4_controller_sfun','p,c',adc,[dac diag],1:2,...
    [470 410 745 590],'left','control');
for k=1:2
    link(mdl,'PiezoHead',k,'ADC',k,'');
    link(mdl,'Control_D0',k,'PiezoHead',k,dac{k});
end
for k=1:4, link(mdl,'ADC',k,'Control_D0',k,adc{k}); end
% 观察是单独的支路，Scope 每路都有独立的输入端。
add_block('simulink/Sinks/Scope',[mdl '/AFE_V'],'NumInputPorts','2','Position',[575 25 640 85]);
for k=1:2, link(mdl,'PiezoHead',k,'AFE_V',k,''); end
if ~exist(fullfile(root,'models'),'dir'), mkdir(fullfile(root,'models')); end
set_param(mdl,'ZoomFactor','FitSystem'); save_system(mdl,fullfile(root,'models',[mdl '.slx']));
end

function stage(m,name,fun,prm,inputs,outputs,active,rect,dir,prefix)
% 每个 Level-2 块内部只保留必要的离散历史，各标量状态在本级直接记录。
path=[m '/' name];
add_block('built-in/Subsystem',path,'Orientation',dir,'Position',rect);
n=numel(outputs);
add_block('simulink/User-Defined Functions/Level-2 MATLAB S-Function',[path '/Core'],...
    'FunctionName',fun,'Parameters',prm,'Position',[240 50 465 50+48*n]);
for j=1:numel(inputs)
    y=50+round(48*n*(j-.5)/numel(inputs));
    add_block('built-in/Inport',[path '/' inputs{j}],'Port',num2str(j),'Position',[35 y-7 65 y+7]);
    link(path,inputs{j},1,'Core',j,'');
end
for j=1:n
    key=outputs{j}; y=50+48*j-24;
    id=[prefix '_' key]; tag=['Log_' key];
    add_block('simulink/Sinks/To Workspace',[path '/' tag],'VariableName',id,'SaveFormat','Timeseries',...
        'ShowName','off','Position',[685 y-14 870 y+14]);
    link(path,'Core',j,tag,1,key);
    idx=find(active==j,1);
    if ~isempty(idx)
        add_block('built-in/Outport',[path '/' key],'Port',num2str(idx),'Position',[930 y+16 960 y+30]);
        link(path,'Core',j,key,1,'');
    end
end
end
function link(m,src,i,dst,j,label)
ln=add_line(m,[src '/' num2str(i)],[dst '/' num2str(j)],'autorouting','on');
if ~isempty(label),set_param(ln,'Name',label);end
end
