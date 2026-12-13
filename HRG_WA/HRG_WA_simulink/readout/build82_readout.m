function info=build82_readout(project)
% 第 82 号原生读出。复用第 81 号标量算术，另建模型，将估计与区间审核分成独立通路。
% 输入输出均为独立标量，1 帧=1/1700 s。重建后重新加载磁盘 SLX 编译检查。
here=fileparts(mfilename('fullpath'));
if nargin<1 || isempty(project), project=fileparts(fileparts(here)); end
old=fullfile(project,'research','reference_event_20261212');
prev=path; restore=onCleanup(@()path(prev)); addpath(old);
base='hrg_wa81_native'; m='hrg_wa82_readout'; target=fullfile(here,[m '.slx']);
assert(~bdIsLoaded(base) && ~bdIsLoaded(m),'生成前请先关闭第 81 和第 82 号读出模型');
load_system(fullfile(old,[base '.slx'])); holdOld=onCleanup(@()close_system(base,0));
new_system(m); holdNew=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','20399',...
    'LoadExternalInput','off','SaveOutput','on','OutputSaveName','yout',...
    'SaveFormat','Dataset','ReturnWorkspaceOutputs','on',...
    'Description','第82号全角数字读出。每步一帧。线性趋势用最新408帧，参考审核用[t0,t1)的425帧。');
src=get_param(base,'ModelWorkspace'); dst=get_param(m,'ModelWorkspace');
vars=whos(src);
for k=1:numel(vars)
    key=vars(k).name; value=getVariable(src,key);
    assert(isscalar(value),'模型工作区仅允许独立标量');
    assignin(dst,key,value);
end
% 参考窗口的噪声按 425 个样点归一。当前帧趋势窗仍为 408 帧。
assignin(dst,'sigS3Box',getVariable(src,'sigS3Box')*sqrt(408/425));
names={'az4_rad','s3_norm','phi2_rad','ref_df_mHz','ref_valid','raw_angle_rad',...
    'ref_strobe','ref_seq','ref_t0','ref_t1','source_status'};
ys=[133 185 82 557 602 31 647 692 737 782 827];
for k=1:11
    y=ys(k); add_block([base '/' names{k}],[m '/' names{k}],'Port',num2str(k),...
        'Position',[50 y-7 80 y+7]);
end
% 顶层上支路给出当前帧斜率，中央支路回看测量区间，下支路为报文有效性及监视信号。
sub(m,'S3_sensor',[165 117 300 212]); build_sensor([m '/S3_sensor'],base);
sub(m,'Trend_408',[395 102 565 245]); trend([m '/Trend_408'],base);
sub(m,'Interval_425',[395 305 565 448]); box425([m '/Interval_425']);
reuse(base,'Packet_Receiver_81',m,'Receiver',[165 535 345 850]);
reuse(base,'Endpoint_History_81',m,'At_endpoint',[650 289 814 451]);
reuse(base,'Reference_Guard_81',m,'Guard',[932 388 1110 638]);
set_param([m '/Guard/SBox'],'Gain','1/425');
reuse(base,'Fisher_Fusion_81',m,'Fusion',[1240 108 1418 345]);
sub(m,'Harmonics',[1530 90 1665 238]); harmonics([m '/Harmonics'],base);
reuse(base,'Causal_Angle_Comp',m,'Angle',[1800 65 1935 205]);
reuse(base,'Direction_Release',m,'Slopes',[2060 117 2195 267]);
reuse(base,'Publication_81',m,'Publish',[2080 426 2250 711]);
% 独立的 26/27 号标量只在 packet_ok 时给出区间和，辅助检验端点与延迟。
for k=1:2
    z=sprintf('Gate%d',k); y=740+70*(k-1);
    add_block('simulink/Signal Routing/Switch',[m '/' z],'Criteria','u2 ~= 0',...
        'Position',[752 y 795 y+46],'ShowName','off');
    wire(m,sprintf('At_endpoint/%d',k),[z '/1']);
    wire(m,'Receiver/5',[z '/2']);
end
add_block('simulink/Sources/Constant',[m '/blank'],'Value','0','SampleTime','1',...
    'Position',[634 851 666 881],'ShowName','off');
wire(m,'blank/1','Gate1/3'); wire(m,'blank/1','Gate2/3');
wire(m,'az4_rad/1','S3_sensor/1'); wire(m,'s3_norm/1','S3_sensor/2');
for k=1:2
    wire(m,sprintf('S3_sensor/%d',k),sprintf('Trend_408/%d',k));
    wire(m,sprintf('S3_sensor/%d',k),sprintf('Interval_425/%d',k));
end
for k=1:3
    wire(m,sprintf('Trend_408/%d',k),sprintf('Fusion/%d',k));
    wire(m,sprintf('Interval_425/%d',k),sprintf('At_endpoint/%d',k));
    wire(m,sprintf('At_endpoint/%d',k),sprintf('Guard/%d',k+2));
end
pick=[4 5 7:11];
for k=1:7, wire(m,[names{pick(k)} '/1'],sprintf('Receiver/%d',k)); end
wire(m,'Receiver/1','Guard/1'); wire(m,'Receiver/2','Guard/2');
wire(m,'Receiver/3','Guard/6'); wire(m,'Receiver/4','At_endpoint/4');
wire(m,'Receiver/1','Fusion/4'); wire(m,'Guard/1','Fusion/5');
wire(m,'az4_rad/1','Harmonics/1'); wire(m,'phi2_rad/1','Harmonics/2');
wire(m,'Fusion/1','Harmonics/3'); wire(m,'raw_angle_rad/1','Angle/1');
wire(m,'Harmonics/1','Angle/2'); wire(m,'Harmonics/2','Angle/3');
wire(m,'Angle/1','Slopes/1'); wire(m,'Fusion/2','Slopes/2');
wire(m,'Angle/1','Publish/1'); wire(m,'Fusion/2','Publish/2');
wire(m,'Fusion/4','Publish/3'); wire(m,'Slopes/3','Publish/4'); wire(m,'Receiver/7','Publish/5');
% 每个诊断端口紧靠信号来源，25 个原语义不变，新增 2 路区间和。
outs={'held_df_mHz','obs_ready','bias_rate_rad_s','ang_ripple_rad','angle_corr_rad',...
    'phi_lead_rad','ref_isolated','box_corrob','sc_resync','pred_mHz','rate80_mrad_s',...
    'rate480_mrad_s','direction','ref_use','ref_age_frames','packet_ok','source_code',...
    'angle_valid','dir_valid','gap_latched','published_angle_rad','published_direction',...
    'last_angle_tick','rx_tick','obs_trusted','sum425_res','sum425_slope'};
from={'Fusion/1','Fusion/2','Harmonics/1','Harmonics/2','Angle/1','Harmonics/3',...
    'Guard/2','Guard/3','Guard/4','Guard/5','Slopes/1','Slopes/2','Slopes/3','Fusion/3',...
    'Receiver/4','Receiver/5','Receiver/6','Publish/1','Publish/2','Publish/3',...
    'Publish/4','Publish/5','Publish/6','Receiver/7','Fusion/5','Gate1/1','Gate2/1'};
xy=[1520 350;1520 408;1785 273;1785 327;2020 348;1785 381;1200 480;1200 534;...
    1200 588;1200 642;2340 142;2340 197;2340 252;1520 466;500 665;500 720;500 775;...
    2390 449;2390 500;2390 551;2390 602;2390 653;2390 704;500 830;1520 520;900 763;900 833];
for k=1:numel(outs)
    x=xy(k,1); y=xy(k,2);
    add_block('built-in/Outport',[m '/' outs{k}],'Port',num2str(k),'Position',[x y-7 x+30 y+7]);
    wire(m,from{k},[outs{k} '/1']);
end
set_param(m,'ZoomFactor','FitSystem');
save_system(m,target); clear holdNew holdOld
info=audit_wa81_strict(m,target,11,27);
end

function sub(p,name,pos)
add_block('built-in/Subsystem',[p '/' name],'Position',pos);
end

function reuse(base,orig,p,name,pos)
add_block([base '/' orig],[p '/' name],'Position',pos,'BackgroundColor','white');
end

function io(p,type,name,k,x,y)
add_block(['built-in/' type],[p '/' name],'Position',[x y-7 x+30 y+7],'Port',num2str(k));
end

function wire(parent,src,dst)
add_line(parent,src,dst,'autorouting','on');
end

function build_sensor(p,b)
% 两个标量输入，各谐波显式产生，输出 S3 残差与每 mHz 灵敏度。
io(p,'Inport','az4',1,27,180); io(p,'Inport','s3',2,27,55);
add_block('simulink/Math Operations/Gain',[p '/Twice'],'Gain','2','Position',[130 238 170 272]);
wire(p,'az4/1','Twice/1');
reuse(b,'Scalar_S3_5',p,'LinearFit',[365 35 490 327]);
wire(p,'s3/1','LinearFit/1');
for k=1:4
    op='cos'; if mod(k,2)==0, op='sin'; end
    a='az4'; if k>2, a='Twice'; end
    n=sprintf('Harmonic%d',k); y=60+55*k;
    add_block('simulink/Math Operations/Trigonometric Function',[p '/' n],...
        'Operator',op,'Position',[225 y-15 265 y+15],'ShowName','off');
    wire(p,[a '/1'],[n '/1']); wire(p,[n '/1'],sprintf('LinearFit/%d',k+1));
end
io(p,'Outport','res',1,572,108); io(p,'Outport','slope',2,572,255);
wire(p,'LinearFit/1','res/1'); wire(p,'LinearFit/2','slope/1');
end

function trend(p,b)
% 双 204 帧差分保留第 81 号线性趋势。当前时刻 k 的最后一项为 x[k]。
names={'res','slope','one'}; outputs={'eff_num','eff_den','warm_iq'};
for k=1:3
    y=55+148*(k-1); nm=names{k}; acc=['CIC_' nm];
    width='204';
    if k==3
        width='408';
        add_block('simulink/Sources/Constant',[p '/one'],'Value','1','SampleTime','1',...
            'Position',[30 y-15 60 y+15],'ShowName','off');
    else
        io(p,'Inport',nm,k,30,y);
    end
    reuse(b,'CIC_DualWindow_408/CIC_Num_204',p,acc,[135 y-25 275 y+25]);
    set_param([p '/' acc '/CombDelay'],'DelayLength',width);
    wire(p,[nm '/1'],[acc '/1']);
    if k<=2
        mult=['triple_' nm]; mem=['previous_' nm]; out=['diff_' nm];
        add_block('simulink/Math Operations/Gain',[p '/' mult],'Gain','3',...
            'Position',[375 y-15 405 y+15],'ShowName','off');
        add_block('simulink/Discrete/Delay',[p '/' mem],'DelayLength','204',...
            'InitialCondition','0','SampleTime','1','Position',[358 y+47 417 y+83],'ShowName','off');
        add_block('simulink/Math Operations/Sum',[p '/' out],'Inputs','|+-',...
            'Position',[476 y-13 502 y+13],'ShowName','off');
        wire(p,[acc '/1'],[mult '/1']); wire(p,[acc '/1'],[mem '/1']);
        wire(p,[mult '/1'],[out '/1']); wire(p,[mem '/1'],[out '/2']);
    else
        out='warm';
        add_block('simulink/Logic and Bit Operations/Compare To Constant',[p '/' out],...
            'relop','>=','const','408','Position',[395 y-15 483 y+15],'ShowName','off');
        wire(p,[acc '/1'],[out '/1']);
    end
    io(p,'Outport',outputs{k},k,589,y); wire(p,[out '/1'],[outputs{k} '/1']);
end
end

function box425(p)
% 增量式单级 CIC。先延迟一帧，再以 z^-425 去掉退出窗口的样本。
% B[k] = B[k-1] + x[k-1] - x[k-426]，区间 [k-425,k)，不使用 x[k]。
names={'res','slope','one'}; outputs={'box_num','box_den','warm_box'};
for k=1:3
    y=50+158*(k-1); nm=names{k};
    if k<3
        io(p,'Inport',nm,k,25,y);
    else
        add_block('simulink/Sources/Constant',[p '/one'],'Value','1','SampleTime','1',...
            'Position',[25 y-15 55 y+15],'ShowName','off');
    end
    lag=['prev_' nm]; mem=['drop_' nm]; delta=['delta_' nm];
    sumname=['acc_' nm]; reg=['state_' nm];
    add_block('simulink/Discrete/Unit Delay',[p '/' lag],'SampleTime','1','InitialCondition','0',...
        'Position',[106 y-18 146 y+18],'ShowName','off');
    add_block('simulink/Discrete/Delay',[p '/' mem],'DelayLength','425','SampleTime','1',...
        'InitialCondition','0','Position',[195 y+52 255 y+88],'ShowName','off');
    add_block('simulink/Math Operations/Sum',[p '/' delta],'Inputs','|+-',...
        'Position',[306 y-14 334 y+14],'ShowName','off');
    add_block('simulink/Math Operations/Sum',[p '/' sumname],'Inputs','|++',...
        'Position',[418 y-14 446 y+14],'ShowName','off');
    add_block('simulink/Discrete/Unit Delay',[p '/' reg],'SampleTime','1','InitialCondition','0',...
        'Orientation','left','Position',[454 y+52 494 y+88],'ShowName','off');
    wire(p,[nm '/1'],[lag '/1']); wire(p,[lag '/1'],[delta '/1']);
    wire(p,[lag '/1'],[mem '/1']); wire(p,[mem '/1'],[delta '/2']);
    wire(p,[delta '/1'],[sumname '/1']); wire(p,[sumname '/1'],[reg '/1']);
    wire(p,[reg '/1'],[sumname '/2']);
    if k==3
        add_block('simulink/Logic and Bit Operations/Compare To Constant',[p '/warm'],...
            'relop','>=','const','425','Position',[547 y-15 630 y+15],'ShowName','off');
        wire(p,[sumname '/1'],'warm/1'); sumname='warm';
    end
    io(p,'Outport',outputs{k},k,690,y); wire(p,[sumname '/1'],[outputs{k} '/1']);
end
end

function harmonics(p,b)
% 第 81 号偏置与纹波通路，所有中间正余弦信号独立连线。
io(p,'Inport','az4',1,30,172); io(p,'Inport','phi2',2,30,335); io(p,'Inport','df',3,30,55);
reuse(b,'Trig_Basis_Scalar',p,'Basis',[170 105 300 412]);
reuse(b,'PRL_IIR64',p,'Phase_IIR',[170 498 300 580]);
reuse(b,'Scalar_Bias_2D9',p,'Bias',[535 40 700 300]);
reuse(b,'Scalar_AngRipple_2D12',p,'Ripple',[535 366 700 568]);
wire(p,'az4/1','Basis/1'); wire(p,'phi2/1','Basis/2');
wire(p,'phi2/1','Phase_IIR/1'); wire(p,'df/1','Bias/1');
for k=1:4
    wire(p,sprintf('Basis/%d',k),sprintf('Bias/%d',k+1));
    wire(p,sprintf('Basis/%d',k+6),sprintf('Bias/%d',k+5));
end
wire(p,'Phase_IIR/1','Ripple/1');
for k=1:6, wire(p,sprintf('Basis/%d',k+4),sprintf('Ripple/%d',k+1)); end
io(p,'Outport','bias',1,798,170); io(p,'Outport','ripple',2,798,467); io(p,'Outport','lead',3,798,615);
wire(p,'Bias/1','bias/1'); wire(p,'Ripple/1','ripple/1'); wire(p,'Phase_IIR/2','lead/1');
end
