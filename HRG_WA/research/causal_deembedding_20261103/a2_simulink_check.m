function report=a2_simulink_check(project)
% 原生离散SOS、驱动滤波、串扰补偿、NCO及滑动平均，逐样本核对Python。
% 输入为保存的物理端口测试流；模型实际计算滤波，不回放期望输出。
root=fileparts(mfilename('fullpath'));
if nargin<1
    project=root;
    while ~isfolder(fullfile(project,'HRG_WA_simulink','piezo_v10'))
        upper=fileparts(project); assert(~strcmp(project,upper),'请传入 HRG_WA 根目录'); project=upper;
    end
end
src=fullfile(project,'research','causal_deembedding_20261103');
for folder={'models',fullfile('evidence','scalar82')}
    if ~isfolder(fullfile(root,folder{1})), mkdir(fullfile(root,folder{1})); end
end
cfg=jsondecode(fileread(fullfile(src,'config.json')));
if ~isfolder(fullfile(root,'models')),mkdir(fullfile(root,'models'));end
short=jsondecode(fileread(fullfile(src,'evidence','window_40','estimates.json')));
long=jsondecode(fileread(fullfile(src,'evidence','window_240','estimates.json')));
a=readmatrix(fullfile(src,'evidence','window_40','stream_scoreboard.csv'));
b=readmatrix(fullfile(src,'evidence','window_240','stream_scoreboard.csv'));
assert(isequal(a(:,1:5),b(:,1:5)));name='hrg_wa_a2_causal_frontend';
if bdIsLoaded(name),close_system(name,0);end
load_system('simulink');new_system(name);mws=get_param(name,'ModelWorkspace');
ts=1/cfg.sample_rate_Hz;
set_param(name,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(ts,17),...
 'StopTime',num2str(a(end,1),17),'ReturnWorkspaceOutputs','on');
% 四路独立端口源。每条时间序列只携带一个电压，不加载对照列。
inputs={'Ux','Uy','AfeX','AfeY'};
outputs={'zx','zy','Ix','Iy','Qx','Qy'};
profiles={'Short_Window_40','Long_Window_240'};
for i=1:4
    tag=inputs{i}; assignin(mws,['in_' tag],timeseries(a(:,i+1),a(:,1)));
    add_block('simulink/Sources/From Workspace',[name '/' tag],'VariableName',['in_' tag],...
        'Interpolate','off','OutputAfterFinalValue','Holding final value',...
        'SampleTime',num2str(ts,17),'Position',[20 110*i 170 110*i+36]);
end
build_profile([name '/Short_Window_40'],short.cases(1).coefficients,40,cfg,[370 55 550 315]);
build_profile([name '/Long_Window_240'],long.cases(1).coefficients,240,cfg,[370 405 550 665]);
for k=1:2
    for i=1:4, ln(name,[inputs{i} '/1'],[profiles{k} '/' num2str(i)]); end
    for i=1:6
        y=45+350*(k-1)+46*(i-1); tag=[outputs{i} '_' num2str(k)]; delay=['Delay_' tag];
        add_block('simulink/Discrete/Unit Delay',[name '/' delay],'SampleTime',num2str(ts,17),...
            'InitialCondition','0','Position',[660 y 695 y+30],'ShowName','off');
        add_block('simulink/Sinks/To Workspace',[name '/Log' tag],'VariableName',['log_' tag],...
            'SaveFormat','Timeseries','Position',[805 y 935 y+30],'ShowName','off');
        ln(name,[profiles{k} '/' num2str(i)],[delay '/1']); ln(name,[delay '/1'],['Log' tag '/1']);
    end
    scope=['Scope_' profiles{k}]; y=80+350*(k-1);
    add_block('simulink/Sinks/Scope',[name '/' scope],'OpenAtSimulationStart','off',...
       'NumInputPorts','6','Position',[1060 y 1130 y+195]);
    for i=1:6, ln(name,['Delay_' outputs{i} '_' num2str(k) '/1'],[scope '/' num2str(i)]); end
end
load_system('dspsnks4');add_block(sprintf('dspsnks4/Spectrum\nAnalyzer'),[name '/Spectrum_AFE_V'],...
 'OpenAtSimulationStart','off','SampleRateSource','Property','SampleRate','40000','SpectrumUnits','dBV','Position',[195 730 320 788]);
ln(name,'AfeX/1','Spectrum_AFE_V/1');
set_param(name,'ZoomFactor','FitSystem');
model=fullfile(root,'models',[name '.slx']); save_system(name,model); audit=scalar_audit(name); out=sim(name);
actual=zeros(size(a,1),12);
for k=1:2
    for i=1:6
        tsig=out.get(['log_' outputs{i} '_' num2str(k)]);
        actual(:,6*(k-1)+i)=tsig.Data(:);
    end
end
expected=[zeros(1,12);a(1:end-1,6:11) b(1:end-1,6:11)];
assert(isequal(size(actual),size(expected)));
error=max(abs(actual-expected),[],'all');assert(error<1e-8);
report=struct('audit',audit,'samples',size(actual,1),'channels',12,'maximum_absolute_difference',error,...
 'profiles',[40 240],'scope','独立原生Simulink离散实现对Python状态算法；不是实时硬件或全闭环');
fid=fopen(fullfile(root,'evidence','scalar82','simulink_scoreboard.json'),'w','n','UTF-8');fprintf(fid,'%s\n',jsonencode(report));fclose(fid);
print(['-s' name],'-dpng','-r120',fullfile(root,'models','a2_structure82.png'));
print(['-s' name '/Short_Window_40'],'-dpng','-r100',fullfile(root,'models','a2_frontend_detail82.png'));
fprintf('A2 Simulink streaming scoreboard: %d samples, max difference %.6g\n',size(actual,1),error);
close_system(name,0);
end

function build_profile(path,c,M,cfg,position)
add_block('built-in/Subsystem',path,'Position',position);ts=num2str(1/cfg.sample_rate_Hz,17);
% 每条驱动先过独立 SOS，再按 2×2 标定系数逐项乘加，输出补偿电荷。
tags={'Ux','Uy','AfeX','AfeY'};
for j=1:4
    y=[255 335 55 475]; v=y(j);
    add_block('built-in/Inport',[path '/' tags{j}],'Port',num2str(j),'Position',[30 v 60 v+14]);
end
drv=cell(1,2);
for j=1:2
    drv{j}=sos(path,['Driver_' num2str(j)],c.driver_sos(j),[tags{j} '/1'],[120 150+80*j]);
end
for i=1:2
    sn=['Feed_' num2str(i)]; y=185+(i-1)*175;
    add_block('simulink/Math Operations/Sum',[path '/' sn],'Inputs','++','Position',[558 y 588 y+55]);
    for j=1:2
        n=sprintf('C%d%d',i,j); v=y+65*(j-1)-10;
        add_block('simulink/Math Operations/Gain',[path '/' n],'Gain',num2str(c.feed_charge_matrix_normalized(i,j),17),...
            'Position',[405 v 485 v+32]);
        ln(path,drv{j},[n '/1']); ln(path,[n '/1'],[sn '/' num2str(j)]);
    end
end
add_block('simulink/Sources/Sine Wave',[path '/NCO_I'],'Amplitude','2','Frequency',num2str(2*pi*cfg.carrier_Hz,17),...
 'Phase',num2str(pi/2,17),'SampleTime',ts,'Position',[850 650 940 680]);
add_block('simulink/Sources/Sine Wave',[path '/NCO_Q'],'Amplitude','2','Frequency',num2str(2*pi*cfg.carrier_Hz,17),...
 'Phase',num2str(pi,17),'SampleTime',ts,'Position',[850 720 940 750]);
outputs={'zx','zy','Ix','Iy','Qx','Qy'};
for j=1:6
    y=[58 478 152 572 282 702]; v=y(j);
    add_block('built-in/Outport',[path '/' outputs{j}],'Port',num2str(j),'Position',[1530 v 1560 v+14]);
end
for j=1:2
 if iscell(c.inverse_sos),es=c.inverse_sos{j};else,es=c.inverse_sos(j,:);end
 % JSON嵌套数组在MATLAB中通常为二维struct；统一为线性section列表。
 endpoint=sos(path,['Inverse_' num2str(j)],es,[tags{j+2} '/1'],[160 20+420*(j-1)]);
 common=sos(path,['Common_' num2str(j)],c.common_sos,['Feed_' num2str(j) '/1'],[650 110+420*(j-1)]);
 sn=['Charge_' num2str(j)];add_block('simulink/Math Operations/Sum',[path '/' sn],'Inputs','++','Position',[1000 40+420*(j-1) 1020 80+420*(j-1)]);
 ln(path,endpoint,[sn '/1']);ln(path,common,[sn '/2']);ln(path,[sn '/1'],[outputs{j} '/1']);
 for phase=1:2
  label={'I','Q'};pn=sprintf('Mix_%s_%d',label{phase},j);ypos=120+130*(phase-1)+420*(j-1);
  add_block('simulink/Math Operations/Product',[path '/' pn],'Position',[1070 ypos 1100 ypos+30]);
  ln(path,[sn '/1'],[pn '/1']);ln(path,['NCO_' label{phase} '/1'],[pn '/2']);endpoint=[pn '/1'];
  for stage=1:2
   bn=sprintf('MA_%s_%d_%d',label{phase},j,stage);
   add_block('simulink/Discrete/Discrete Filter',[path '/' bn],'Numerator',mat2str(ones(1,M)/M,17),'Denominator','1',...
    'SampleTime',ts,'Position',[1140+140*(stage-1) ypos 1260+140*(stage-1) ypos+40]);
   ln(path,endpoint,[bn '/1']);endpoint=[bn '/1'];
  end
  ln(path,endpoint,[outputs{2+2*(phase-1)+j} '/1']);
 end
end

note=Simulink.Annotation(path,sprintf('限带逆滤波E_j与共同L的系数按z^{-1}递增；全零初始状态\nM=%d，两级滑窗的FIR中心延迟=(M-1)/40kHz\n串扰补偿使用独立夹具CdsH与因果重建驱动；严禁读取未来样本',M));
note.Position=[20 -120];
end

function endpoint=sos(path,prefix,sections,source,xy)
if iscell(sections),sections=[sections{:}];end
endpoint=source;
for k=1:numel(sections)
 sec=sections(k);n=[prefix '_SOS' num2str(k)];
 add_block('simulink/Discrete/Discrete Filter',[path '/' n],'Numerator',mat2str(sec.b(:)',17),...
  'Denominator',mat2str(sec.a(:)',17),'SampleTime','1/40000',...
  'Position',[xy(1)+160*(k-1) xy(2) xy(1)+140+160*(k-1) xy(2)+45]);
 ln(path,endpoint,[n '/1']);endpoint=[n '/1'];
end
end
function ln(path,a,b),add_line(path,a,b,'autorouting','on');end


function audit=scalar_audit(m)
% 逐层审查可见端口，诊断与时序输出也必须为单个实数。
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','off','Type','Block');
types=get_param(blocks,'BlockType');
assert(~any(ismember(types,{'Mux','Demux','BusCreator','BusSelector','BusAssignment','Selector','StateSpace','MATLABFcn'})));
feval(m,[],[],[],'compile');
cleanup=onCleanup(@()feval(m,[],[],[],'term')); ports=0;
for j=1:numel(blocks)
    b=blocks{j}; w=get_param(b,'CompiledPortWidths'); q=[w.Inport(:);w.Outport(:)];
    assert(all(q==1),'检测到非标量端口 %s',b); ports=ports+numel(q);
    t=get_param(b,'CompiledPortDataTypes');
    assert(~any(startsWith([t.Inport(:);t.Outport(:)],'Bus:')));
end
audit=struct('blocks',numel(blocks),'scalar_ports',ports,'non_scalar',0);
end
