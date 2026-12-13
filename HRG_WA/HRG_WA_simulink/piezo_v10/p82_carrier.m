function mdl=p82_carrier(root,mdl,p,c,pp,kind,bench)
% 载波整机生成器。各变体共用显式两通道接线，控制内核按原工程选择。
% 根目录保存脚本，models 保存模型，仪器读取分立的单通道信号。
% kind 对应 p10、e、p101、p102、p103、quality、comp、sn。
folder=fullfile(root,'models'); if ~isfolder(folder),mkdir(folder);end
addpath(folder); home=fileparts(mfilename('fullpath'));
if bdIsLoaded(mdl),close_system(mdl,0);end
mode=kind; lib=''; quality=''; nd=18; adc='p101_adc_sfun'; ctrl='p101_sfun';
switch kind
    case 'p10'
        [Ad,Bd,x0]=p10_plant(pp); adc='p10_adc_sfun'; ctrl='p10_controller_sfun'; nd=7;
    case 'e'
        [Ad,Bd,x0]=p10e_plant(pp); adc='p10_adc_sfun'; ctrl='p10e_sfun'; nd=7;
    case {'p101','p102'}
        [Ad,Bd,x0]=p101_plant(pp);
        if strcmp(kind,'p102'), lib='hrg_wa_v10_2_modules'; end
    otherwise
        [Ad,Bd,x0]=pcn_plant(pp); adc='pcn_adc_sfun'; ctrl='pcn_sfun'; mode='p103';
        lib='hrg_wa_v10_2_cn_modules';
        if ~strcmp(kind,'p103'), quality='quality_sfun'; end
        if strcmp(kind,'comp'), ctrl='comp_sfun'; end
        if strcmp(kind,'sn'), ctrl='sn_sfun'; nd=23; quality='sn_quality_sfun'; end
end
names={'Mechanical_Head','Drive_Electronics','Piezo_Sensor_Port','Charge_Amplifier','Analog_Front_End'};
rows={1:4,5:6,7:8,9:10,11:12};
states={'qX','qY','dqX','dqY','driverX','driverY','nodeX','nodeY','cvX','cvY','afeX','afeY','dacX','dacY'};
if ~isempty(lib)
    libdir=folder;
    if ~strcmp(kind,mode), libdir=fullfile(home,'revision_v10_2_cn','models'); end
    addpath(libdir); filename=fullfile(libdir,[lib '.slx']);
    if ~bdIsLoaded(lib)
        if isfile(filename), load_system(filename); end
        if bdIsLoaded(lib) && getSimulinkBlockHandle([lib '/Mechanical_Head/qX'])<0
            close_system(lib,0);
        end
        if ~bdIsLoaded(lib)
            new_system(lib,'Library');set_param(lib,'Lock','off');
            for j=1:5
                y=40+(j-1)*265;
                part([lib '/' names{j}],rows{j},states,[90 y 335 y+218]);
            end
            set_param(lib,'Description','五个模块均逐标量读取 12 个同拍物理量及 DAC X/Y，每个状态只有一个单位延时。');
            if strcmp(mode,'p103'), pcn_annotate(lib); end
            save_system(lib,filename); set_param(lib,'Lock','on');
        end
    end
end
new_system(mdl); mw=get_param(mdl,'ModelWorkspace');
assignin(mw,'p',p); if ~isempty(c),assignin(mw,'c',c);end
assignin(mw,'plant_p',pp); assignin(mw,'Ad',Ad); assignin(mw,'Bd',Bd); assignin(mw,'x0',x0);
set_param(mdl,'Solver','FixedStepDiscrete','FixedStep','p.Ts','StopTime','p.duration',...
    'ReturnWorkspaceOutputs','on','Description',['十二状态压电全角闭环，标量接口。变体 ' kind '，合成参数。']);
plant='Piezo_Head_and_Circuits'; hp=[mdl '/' plant];
sub(hp,[380 140 635 280]);
make_head(hp,lib,names,rows,states,mode);
if bench
    % 独立两频驱动，按原时刻取正弦与余弦，不依赖打包的输入时间表。
    for j=1:2
        y=175+70*(j-1); n=states{12+j};
        amp={'.03','.02'}; hz={'2*pi*900','2*pi*1100'}; phi={'0','pi/2'};
        add_block('simulink/Sources/Sine Wave',[mdl '/' n],'Amplitude',amp{j},'Frequency',hz{j},...
            'Phase',phi{j},'SampleTime','p.Ts','Position',[180 y-20 235 y+20]);
        link(mdl,[n '/1'],pn(plant,j));
        add_block('simulink/Sinks/Terminator',[mdl '/open_' n],'Position',[740 y-10 760 y+10]);
        link(mdl,pn(plant,j),['open_' n '/1']);
    end
else
    ad='ADC_Interface'; dc='Digital_Control_and_DAC';
    sub([mdl '/' ad],[775 140 966 280]);
    sub([mdl '/' dc],[402 415 830 570]);set_param([mdl '/' dc],'Orientation','left');
    na=4; if nd==7, na=2; end
    make_adc([mdl '/' ad],adc,na,mode);
    make_controller([mdl '/' dc],ctrl,quality,na,nd,mode);
    for j=1:2
        link(mdl,pn(plant,j),pn(ad,j)); link(mdl,pn(dc,j),pn(plant,j));
    end
    for j=1:na, link(mdl,pn(ad,j),pn(dc,j)); end
    set_param([mdl '/' dc],'Description','先按上一状态输出 DAC，再读取本拍 ADC。状态机延续原窗口时序。每个诊断量有独立记录端。');
end
p82_spectra(mdl,kind);
if strcmp(kind,'p103'),pcn_annotate(mdl);end
set_param(mdl,'ZoomFactor','FitSystem');save_system(mdl,fullfile(folder,[mdl '.slx']));
end

function make_head(p,lib,names,rows,s,mode)
% 仅在物理表头内部使用同级 local 标签。每个标签始终只代表一个标量。
% 五组的每一行都用当前十二状态和同拍 DAC，保留互易加载，不对各组单独离散。
for j=1:2
    x=120+(j-1)*415; io(p,'Inport',s{12+j},j,x,35);
    go(p,[s{12+j} '/1'],s{12+j},x+115,35);
end
statekey=[mode '_states']; if strcmp(mode,'e'), statekey='e_state';end
for g=1:5
    x=40+mod(g-1,2)*945; y=135+floor((g-1)/2)*530; n=names{g};
    if isempty(lib),part([p '/' n],rows{g},s,[x+220 y x+445 y+420]);
    else,add_block([lib '/' n],[p '/' n],'Position',[x+220 y x+445 y+420]);end
    for k=1:14
        tag=s{k}; nm=[n '_' tag]; pos=y+15+30*(k-1);
        add_block('simulink/Signal Routing/From',[p '/' nm],'GotoTag',tag,...
            'ShowName','off','Position',[x pos-10 x+106 pos+10]);
        link(p,[nm '/1'],pn(n,k));
    end
    idx=rows{g};
    for a=1:numel(idx)
        k=idx(a); pos=round(y+420*(a-.5)/numel(idx)); src=pn(n,a);
        go(p,src,s{k},x+520,pos); recorder(p,src,statekey,k,x+687,pos+29);
        if k>=11
            io(p,'Outport',['out_' s{k}],k-10,x+723,pos-40);
            link(p,src,['out_' s{k} '/1']);
        end
    end
    for j=1:2:numel(idx)
        labels={'Displacement_m','Velocity_m_s','Driver_V','Sensor_Port_V','Charge_Amp_V','AFE_V'};
        if ~strcmp(mode,'p10'),labels{1}='Motional_Charge_C';labels{2}='Charge_Velocity_C_s';end
        pos=round(y+420*j/numel(idx));
        scope(p,['Scope_' labels{(idx(j)+1)/2}],{pn(n,j),pn(n,j+1)},x+565,pos-20);
    end
end
set_param(p,'Description','表头内部 local 标签与独立物理量一一对应。各状态保存于所在物理模块的 Unit Delay。');
end

function part(p,idx,s,pos)
% 内含 2 或 4 条独立递推支路。每个增益只读取 Ad/Bd 中的一个静态系数。
sub(p,pos);
for j=1:14
    y=35+45*(j-1);
    io(p,'Inport',s{j},j,30,y); go(p,[s{j} '/1'],['Sample_' s{j}],122,y);
end
for k=1:numel(idx)
    i=idx(k); x=310+mod(k-1,2)*855; y=50+floor((k-1)/2)*765;
    add_block('simulink/Math Operations/Sum',[p '/SumA_' s{i}],'Inputs',repmat('+',1,12),...
        'IconShape','rectangular','Position',[x+321 y-17 x+351 y+523]);
    add_block('simulink/Math Operations/Sum',[p '/SumB_' s{i}],'Inputs','++',...
        'IconShape','rectangular','Position',[x+321 y+523+8 x+351 y+621]);
    for j=1:14
        tag=[s{i} '_from_' s{j}]; gn=[s{i} '_gain_' s{j}]; yy=y+45*(j-1);
        add_block('simulink/Signal Routing/From',[p '/' tag],'GotoTag',['Sample_' s{j}],...
            'ShowName','off','Position',[x yy-10 x+132 yy+10]);
        if j<=12
            coefficient=sprintf('Ad(%d,%d)',i,j); dest=pn(['SumA_' s{i}],j);
        else
            coefficient=sprintf('Bd(%d,%d)',i,j-12);dest=pn(['SumB_' s{i}],j-12);
        end
        add_block('simulink/Math Operations/Gain',[p '/' gn],'Gain',coefficient,...
            'ShowName','off','Position',[x+165 yy-16 x+262 yy+16]);
        link(p,[tag '/1'],[gn '/1']);link(p,[gn '/1'],dest);
    end
    yy=y+260; plus=['Next_' s{i}]; reg=['State_' s{i}]; outlet=['out_' s{i}];
    add_block('simulink/Math Operations/Sum',[p '/' plus],'Inputs','|++','Position',[x+411 yy-14 x+439 yy+14]);
    add_block('simulink/Discrete/Unit Delay',[p '/' reg],'SampleTime','p.Ts',...
        'InitialCondition',sprintf('x0(%d)',i),'Position',[x+523 yy-23 x+585 yy+23]);
    io(p,'Outport',outlet,k,x+675,yy);
    link(p,['SumA_' s{i} '/1'],[plus '/1']);link(p,['SumB_' s{i} '/1'],[plus '/2']);
    link(p,[plus '/1'],[reg '/1']);link(p,[reg '/1'],[outlet '/1']);
end
end

function make_adc(p,fun,na,mode)
% AFE 电压两路，带噪声版本增加 X/Y 独立截幅标志。
sfun(p,'ADC',fun,'p',[335 90 507 278]);
names={'afeX','afeY'}; outs={'sampleX','sampleY','clipX','clipY'};
for j=1:2
    y=137+(j-1)*94;io(p,'Inport',names{j},j,40,y);src=[names{j} '/1'];
    if na==2 && j==2
        add_block('simulink/Math Operations/Gain',[p '/GainY'],'Gain','p.gain_y','Position',[147 y-19 230 y+19]);
        link(p,src,'GainY/1');src='GainY/1';
    end
    link(p,src,pn('ADC',j));
end
for j=1:na
    y=round(90+188*(j-.5)/na);io(p,'Outport',outs{j},j,768,y);
    link(p,pn('ADC',j),[outs{j} '/1']);recorder(p,pn('ADC',j),[mode '_adc'],j,865,y);
end
scope(p,'Scope_ADC',{'ADC/1','ADC/2'},572,355);
end

function make_controller(p,fun,quality,na,nd,mode)
% 封存的窗口和反馈递推内核，输入电压与 clip 独立。诊断口只供记录与观察。
in={'adcX','adcY','clipX','clipY'}; params='p,c'; if nd==7, params='p'; end
dc='Validated_Kernel'; low=80+42*(nd+2);
sfun(p,dc,fun,params,[260 80 485 low]);
for j=1:na
    yy=round(80+(low-80)*(j-.5)/na);io(p,'Inport',in{j},j,38,yy);
    link(p,[in{j} '/1'],pn(dc,j));
end
dk=[mode '_dac']; if strcmp(mode,'p10'),dk='p10_control';end
diag=[mode '_diagnostics'];if nd==7,diag=[mode '_iq'];end
for j=1:2
    y=101+42*(j-1); names={'dacX','dacY'}; io(p,'Outport',names{j},j,775,y);
    link(p,pn(dc,j),[names{j} '/1']);recorder(p,pn(dc,j),dk,j,955,y);
end
labels={'Ix','Iy','Qx','Qy','omega','energy','linearity','valid','frame_id','start','end','center','available',...
    'dac_clip_count','adc_clip','virtual_rate','age','frame_clip','rawIx','rawIy','rawQx','rawQy','rawValid'};
if nd==7, labels{6}='amplitude';labels{7}='sat';end
for j=1:nd
    y=185+42*(j-1);src=pn(dc,j+2);recorder(p,src,diag,j,845,y);
    ph=get_param([p '/' dc],'PortHandles'); set_param(ph.Outport(j+2),'Name',labels{j});
end
scope(p,'Scope_IQ',{'Validated_Kernel/3','Validated_Kernel/4','Validated_Kernel/5','Validated_Kernel/6'},660,low+86);
scope(p,'Scope_DAC',{'Validated_Kernel/1','Validated_Kernel/2'},890,low+86);
if nd>7
    scope(p,'Scope_PLL',{'Validated_Kernel/7'},1060,low+86);
    scope(p,'Scope_Validity',{'Validated_Kernel/8','Validated_Kernel/9','Validated_Kernel/10'},1220,low+86);
    scope(p,'Scope_Timestamps',{'Validated_Kernel/12','Validated_Kernel/13','Validated_Kernel/14','Validated_Kernel/15'},1400,low+86);
    scope(p,'Scope_Clips',{'Validated_Kernel/16','Validated_Kernel/17','Validated_Kernel/20'},1580,low+86);
    scope(p,'Scope_Age',{'Validated_Kernel/19'},1740,low+86);
end
if ~isempty(quality)
    qp=[p '/Quality_Monitor'];sub(qp,[1230 164 1450 low]);
    sfun(qp,'Read_Only_Quality',quality,'p',[240 70 490 70+42*nd]);
    for j=1:nd
        io(qp,'Inport',labels{j},j,35,91+42*(j-1));
        link(p,pn(dc,j+2),pn('Quality_Monitor',j));
        link(qp,[labels{j} '/1'],pn('Read_Only_Quality',j));
    end
    groups={1,2:3,4,5,6:8,9,10,11}; labs={'归一化能量','归一化Q残差','正交残差','锁相检测残差','时间戳差值_us','有效性','锁相频率_Hz','能量误差百分比'};
    for j=1:8
        refs=arrayfun(@(k)pn('Read_Only_Quality',k),groups{j},'UniformOutput',false);
        scope(qp,labs{j},refs,680,100+98*(j-1));
    end
end
end

function sub(p,pos)
add_block('built-in/Subsystem',p,'Position',pos);
end
function io(p,kind,n,i,x,y)
add_block(['built-in/' kind],[p '/' n],'Port',num2str(i),'Position',[x y-7 x+30 y+7]);
end
function go(p,src,n,x,y)
add_block('simulink/Signal Routing/Goto',[p '/send_' n],'GotoTag',n,'TagVisibility','local',...
    'ShowName','off','Position',[x y-10 x+136 y+10]);
link(p,src,['send_' n '/1']);
end
function recorder(p,src,key,k,x,y)
n=sprintf('%s_%02d',key,k);
add_block('simulink/Sinks/To Workspace',[p '/' n],'VariableName',n,'SaveFormat','Timeseries',...
    'ShowName','off','Position',[x y-12 x+165 y+12]);link(p,src,[n '/1']);
end
function scope(p,n,refs,x,y)
add_block('simulink/Sinks/Scope',[p '/' n],'OpenAtSimulationStart','off','NumInputPorts',num2str(numel(refs)),...
    'Position',[x y x+59 y+46]);
for k=1:numel(refs),link(p,refs{k},pn(n,k));end
end
function sfun(p,n,fn,args,pos)
add_block('simulink/User-Defined Functions/Level-2 MATLAB S-Function',[p '/' n],...
    'FunctionName',fn,'Parameters',args,'Position',pos);
end
function name=pn(n,k)
name=sprintf('%s/%d',n,k);
end
function link(p,src,dst)
add_line(p,src,dst,'autorouting','on');
end
