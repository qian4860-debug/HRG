function info=build81_native(project,folder)
% #81 在已保存的 #80 v2 副本上更换参考入口，保留校准、因果积分和 OLS 原生算术。
% 输出为可独立加载的普通 SLX。模型无回调、数组端口、用户函数块或工作区数据源。
here=fileparts(mfilename('fullpath'));
if nargin<1 || isempty(project), project=fileparts(fileparts(here)); end
if nargin<2 || isempty(folder), folder=here; end
old=fullfile(project,'research','guard_joint_rtl_20261210','hrg_wa80_native.slx');
m='hrg_wa81_native'; file=fullfile(folder,[m '.slx']);
assert(isfile(old) && ~bdIsLoaded(m),'请确认原模型存在并先关闭第 81 号模型');
% 临时生成，编译并审计通过后才替换已有输出。
work=tempname; mkdir(work); tmp=fullfile(work,[m '.slx']);
copyfile(old,tmp); load_system(tmp);
g=onCleanup(@()close_system(m,0));
set_param(m,'Description',['第81号全角数字读出，每步1/1700 s。参考按区间端点审核。' ...
    '前13口为内部量，外部使用 angle_valid 和 dir_valid，断点后保持末个连续相对角。']);
G='Reference_Guard_80'; F='Fisher_Fusion_Guard_80';
R='Packet_Receiver_81'; H='Endpoint_History_81'; A='Publication_81';
% 彻底拆除原始参考的两条旁路，去掉按本地固定相位触发的边缘计数器。
for k=1:5, detach([m '/' G],k); end
detach([m '/' F],4);
p=[m '/' G];
for name={'Edge','FrameIdx','FrameInc','At637','CycCnt','CycIsZero','CycAt424','CycInc','CycWrap','CycNext'}
    path=[p '/' name{1}]; ph=get_param(path,'PortHandles');
    for h=ph.Outport
        e=get_param(h,'Line'); if e~=-1, delete_line(e); end
    end
    delete_block(path);
end
portin(p,'Edge',6,20,460);
join(p,'Edge',{'EdgeActive/1','CurIsoD/2','CurCorD/2','CurRsyD/2','CurPrdD/2'});
p=[m '/' F];
% 可选消融，独立 I/Q 成立时把参考权重置零。按帧选择，不使用初角或试验标签。
assignin(get_param(m,'ModelWorkspace'),'preferIQ',0);
blk(p,'Sources/Constant','PreferIQ',[760 540 855 568],'Value','preferIQ','SampleTime','1');
blk(p,'Logic and Bit Operations/Compare To Constant','ModeIQ',[875 540 940 568],'relop','==','const','1');
blk(p,'Logic and Bit Operations/Logical Operator','AllowRefWeight',[982 520 1040 575],...
    'Operator','NAND','Inputs','2');
set_param([p '/RefUse'],'Inputs','3');
link(p,'PreferIQ','ModeIQ',1); link(p,'ModeIQ','AllowRefWeight',1);
link(p,'IQStandOk','AllowRefWeight',2); link(p,'AllowRefWeight','RefUse',3);
portout(p,'actual_use',3,'RefUse',2400,450);
portout(p,'full_816',4,'HitCold816',2400,530);
portout(p,'obs_trusted',5,'Trusted',2400,610);

inputs={'ref_strobe','ref_seq','ref_t0','ref_t1','source_status'};
for i=1:5
    portin(m,inputs{i},6+i,20,450+55*i);
    set_param([m '/' inputs{i}],'PortDimensions','1','SampleTime','1','Interpolate','off');
end
receiver([m '/' R]); history81([m '/' H]); publish81([m '/' A]);
src=[{'ref_df_mHz','ref_valid'},inputs];
for i=1:7, link(m,src{i},R,i); end
link(m,[R '/1'],G,1); link(m,[R '/2'],G,2); link(m,[R '/3'],G,6);
link(m,[R '/1'],F,4);
for i=1:3
    link(m,['CIC_DualWindow_408/' num2str(i+2)],H,i);
    link(m,[H '/' num2str(i)],G,i+2);
end
link(m,[R '/4'],H,4);
src={'Causal_Angle_Comp/1',[F '/2'],[F '/4'],'Direction_Release/3',[R '/7']};
for i=1:5, link(m,src{i},A,i); end
new={'ref_use','ref_age_frames','packet_ok','source_code','angle_valid','dir_valid',...
    'gap_latched','published_angle_rad','published_direction','last_angle_tick','rx_tick','obs_trusted'};
src={[F '/3'],[R '/4'],[R '/5'],[R '/6'],[A '/1'],[A '/2'],[A '/3'],[A '/4'],...
    [A '/5'],[A '/6'],[R '/7'],[F '/5']};
for k=1:12, portout(m,new{k},13+k,src{k},1810,65*k); end
set_param([m '/' G],'Name','Reference_Guard_81');
set_param([m '/' F],'Name','Fisher_Fusion_81');
set_param([m '/' R],'BackgroundColor','lightBlue');
set_param([m '/' H],'BackgroundColor','lightBlue');
set_param([m '/' A],'BackgroundColor','[0.78 0.94 0.82]');
set_param(m,'ZoomFactor','FitSystem');
save_system(m,tmp); clear g
info=audit_wa81_strict(m,tmp,11,25);
copyfile(tmp,file,'f'); disp(info);
end

function receiver(p)
% 报文接收。独立保存最近见过的端点和最近合法值，旧报文不能恢复有效性。
% 端点相对首样点用 double 精确整数表示。rx_tick 在本地计数，与报文字段独立。
add_block('built-in/Subsystem',p,'Position',[180 475 380 760]);
names={'df','valid','strobe','seq','t0','t1','status'};
for i=1:numel(names), portin(p,names{i},i,15,100*i); end
for k=[0:6 20 50 212 425 445 637 65536]
    const(p,['k' num2str(k)],k);
end
const(p,'minus1',-1);
reg(p,'tick',0); reg(p,'seen',-1); reg(p,'stamp',-1);
reg(p,'stored',50); reg(p,'keep',0);
arith(p,'next','++','tick','k1'); link(p,'next','tick',1);
arith(p,'elapsed','+-','tick','stamp');
rel(p,'has_last','stamp','>=','k0'); rel(p,'limit','elapsed','>=','k445');
logic(p,'timeout','AND','has_last','limit');
rel(p,'running','status','==','k1'); rel(p,'pulse','strobe','==','k1');
arith(p,'latency','+-','tick','t1');
rel(p,'not_future','latency','>=','k0'); rel(p,'not_late','latency','<=','k20');
rel(p,'after_first','t1','>=','k637'); rel(p,'newer','t1','>','seen');
arith(p,'span','+-','t1','t0'); rel(p,'pair','span','==','k425');
arith(p,'time_in_grid','+-','t1','k212');
op(p,'Math Operations/Product','index',{'time_in_grid','k425'},'Inputs','*/');
op(p,'Math Operations/Rounding Function','whole',{'index'},'Operator','floor');
rel(p,'aligned','whole','==','index');
op(p,'Math Operations/Math Function','seq16',{'whole','k65536'},'Operator','mod');
rel(p,'seq_ok','seq','==','seq16');
logic(p,'header','AND','after_first','newer','not_future','not_late','pair','aligned','seq_ok');
logic(p,'consume','AND','header','running','pulse');
sel(p,'mark_seen','t1','consume','seen'); link(p,'mark_seen','seen',1);
arith(p,'center','+-','df','k50');
op(p,'Math Operations/Abs','distance',{'center'});
rel(p,'in_range','distance','<=','k6'); rel(p,'good_bit','valid','==','k1');
logic(p,'data_ok','AND','in_range','good_bit');
logic(p,'accepted','AND','consume','data_ok');
sel(p,'new_stamp','t1','accepted','stamp'); link(p,'new_stamp','stamp',1);
sel(p,'cache','df','accepted','stored'); link(p,'cache','stored',1);
arith(p,'delta','+-','tick','new_stamp'); rel(p,'seen_good','new_stamp','>=','k0');
sel(p,'age','delta','seen_good','minus1');
logic(p,'fresh','NOT','timeout'); logic(p,'no_new','NOT','consume');
rel(p,'was_live','keep','==','k1');
logic(p,'retain','AND','running','fresh','was_live','no_new');
logic(p,'live','OR','retain','accepted');
logic(p,'invalid','NOT','live'); logic(p,'event','OR','accepted','invalid');
sel(p,'live_d','k1','live','k0'); link(p,'live_d','keep',1);
sel(p,'safe','cache','live','k50');
% 状态码 0 等待、1 持有、2 数值待审、3 明确无效、4 坏头、5 到期、6 断流。
sel(p,'idle','k1','live','k0'); sel(p,'when_idle','k5','timeout','idle');
sel(p,'payload','k2','data_ok','k3'); sel(p,'on_event','payload','header','k4');
sel(p,'on_line','on_event','pulse','when_idle'); sel(p,'reason','on_line','running','k6');
outs={'safe','live_d','event','age','accepted','reason','tick'};
for k=1:7, portout(p,['out_' outs{k}],k,outs{k},1800,100*k); end
Simulink.BlockDiagram.arrangeSystem(p);
end

function history81(p)
% 三条独立标量历史链。只在合法接收时选中 0..20 中的实际延迟。
% 拒绝事件时 guard 不读统计量。保留第 80 号 408 帧箱式窗的定义。
add_block('built-in/Subsystem',p,'Position',[470 500 645 660]);
names={'box_num','box_den','warm_iq','age'};
for j=1:4, portin(p,names{j},j,10,160*j); end
for i=1:20
    x=140+(i-1)*185; a=sprintf('lag_%02d',i);
    blk(p,'Logic and Bit Operations/Compare To Constant',a,[x 25 x+80 52],...
        'relop','==','const',num2str(i));
    link(p,'age',a,1);
    for j=1:3
        y=160*j; current=sprintf('tap%d_%02d',j,i); pick=sprintf('select%d_%02d',j,i);
        if i==1
            prev=names{j}; prior=prev;
        else
            prev=sprintf('tap%d_%02d',j,i-1); prior=sprintf('select%d_%02d',j,i-1);
        end
        blk(p,'Discrete/Unit Delay',current,[x y-52 x+45 y-22],'SampleTime','1');
        blk(p,'Signal Routing/Switch',pick,[x+65 y x+110 y+50],'Criteria','u2 ~= 0');
        link(p,prev,current,1); link(p,current,pick,1); link(p,a,pick,2); link(p,prior,pick,3);
        if i==20, portout(p,['aligned_' names{j}],j,pick,x+185,y+20); end
    end
end
end

function publish81(p)
% 首次就绪时建立相对角原点。中断后锁存断点，角度和帧号停在末个连续样点。
% 即使累计角失效，重新积满 816 个可信样点的局部方向仍可独立恢复。
add_block('built-in/Subsystem',p,'Position',[1260 875 1460 1100]);
names={'corr','ready','full','dir','tick'};
for k=1:5, portin(p,names{k},k,20,85*k); end
const(p,'zero',0); const(p,'one',1);
reg(p,'base',0); reg(p,'started',0); reg(p,'broken',0); reg(p,'last',0); reg(p,'at',-1);
rel(p,'ok','ready','==','one'); rel(p,'already','started','==','one');
rel(p,'gap_before','broken','==','one'); logic(p,'not_ok','NOT','ok');
logic(p,'start','OR','already','ok'); logic(p,'new_gap','AND','already','not_ok');
logic(p,'gap','OR','gap_before','new_gap'); logic(p,'contiguous','NOT','gap');
logic(p,'angle_ok','AND','ok','contiguous');
sel(p,'start_d','one','start','zero'); link(p,'start_d','started',1);
sel(p,'gap_d','one','gap','zero'); link(p,'gap_d','broken',1);
sel(p,'origin','base','already','corr'); link(p,'origin','base',1);
arith(p,'relative','+-','corr','origin');
sel(p,'position','relative','angle_ok','last'); link(p,'position','last',1);
sel(p,'time','tick','angle_ok','at'); link(p,'time','at',1);
rel(p,'nonzero','dir','~=','zero'); logic(p,'dir_ok','AND','nonzero','full');
sel(p,'published','dir','dir_ok','zero');
outs={'angle_ok','dir_ok','gap','position','published','time'};
for k=1:6, portout(p,['out_' outs{k}],k,outs{k},1200,90*k); end
Simulink.BlockDiagram.arrangeSystem(p);
end

% 以下仅为建模时的原生块构造器。模型运行时不执行脚本。
function detach(path,k)
h=get_param(path,'PortHandles'); line=get_param(h.Inport(k),'Line');
if line~=-1, delete_line(line); end
end

function portin(p,name,k,x,y)
blk(p,'built-in/Inport',name,[x y x+30 y+14],'Port',num2str(k));
end

function portout(p,name,k,source,x,y)
blk(p,'built-in/Outport',name,[x y x+30 y+14],'Port',num2str(k));
link(p,source,name,1);
end

function join(p,src,targets)
for i=1:numel(targets), add_line(p,[src '/1'],targets{i},'autorouting','on'); end
end

function link(p,src,dst,idx)
if ~contains(src,'/'), src=[src '/1']; end
add_line(p,src,[dst '/' num2str(idx)],'autorouting','on');
end

function op(p,type,name,src,varargin)
i=numel(find_system(p,'SearchDepth',1,'Type','Block'));
x=130+mod(i,10)*150; y=25+floor(i/10)*90;
blk(p,type,name,[x y x+65 y+38],varargin{:});
for k=1:numel(src), link(p,src{k},name,k); end
end

function reg(p,name,initial)
op(p,'Discrete/Unit Delay',name,{},'SampleTime','1','InitialCondition',num2str(initial));
end

function const(p,name,value)
op(p,'Sources/Constant',name,{},'SampleTime','1','Value',num2str(value));
end

function arith(p,name,signs,a,b)
op(p,'Math Operations/Sum',name,{a,b},'Inputs',signs);
end

function rel(p,name,a,operator,b)
op(p,'Logic and Bit Operations/Relational Operator',name,{a,b},'Operator',operator);
end

function logic(p,name,operator,varargin)
op(p,'Logic and Bit Operations/Logical Operator',name,varargin,'Operator',operator,'Inputs',num2str(numel(varargin)));
end

function sel(p,name,a,control,b)
op(p,'Signal Routing/Switch',name,{a,control,b},'Criteria','u2 ~= 0');
end

function blk(parent,type,name,pos,varargin)
if ~startsWith(type,'built-in/'), type=['simulink/' type]; end
add_block(type,[parent '/' name],'Position',pos,varargin{:});
end
