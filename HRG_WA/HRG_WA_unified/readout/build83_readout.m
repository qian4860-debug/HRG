function build83_readout(project)
% 第83号。只拷贝已标量化的原生算术与接收器。参考审核、对齐和预测重新连线。
% 单步为 1/1700 s，模型工作区常数都为标量，保存后不依赖旧模型或外部脚本。
here=fileparts(mfilename('fullpath')); if nargin<1, project=fileparts(fileparts(here)); end
base='hrg_wa82_readout'; m='WA_Guard_Nav'; p=waReadoutPara();
assert(~bdIsLoaded(base) && ~bdIsLoaded(m),'请先保存并关闭同名模型');
load_system(fullfile(project,'HRG_WA_simulink','readout',[base '.slx']));
cl1=onCleanup(@()close_system(base,0)); %#ok<NASGU>
new_system(m); cl2=onCleanup(@()close_system(m,0)); %#ok<NASGU>
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','20399',...
    'LoadExternalInput','off','SaveOutput','on','OutputSaveName','yout',...
    'SaveFormat','Dataset','ReturnWorkspaceOutputs','on',...
    'Description','第83号。每步一帧，频差 mHz，角度 rad。edge 有效时 code=1 支持频差，-1 支持参考异常，0 拒判。');
src=get_param(base,'ModelWorkspace'); dst=get_param(m,'ModelWorkspace');
vars=whos(src);
for k=1:numel(vars)
    key=vars(k).name; value=getVariable(src,key);
    assert(isscalar(value)); assignin(dst,key,value);
end
for key={'commonBound','origin','dynamicSigma','jump','phaseFloor','boxBound','axis4','minCos','sigmaRef','trendCap'}
    assignin(dst,key{1},p.(key{1}));
end
assignin(dst,'thresholdK',p.kHi);
ins={'az4_rad','s3_norm','phi2_rad','ref_df_mHz','ref_valid','raw_angle_rad',...
    'ref_strobe','ref_seq','ref_t0','ref_t1','source_status'};
ys=[124 178 335 665 712 34 759 806 853 900 947];
for k=1:11
    y=ys(k); add_block([base '/' ins{k}],[m '/' ins{k}],'Port',num2str(k),'Position',[50 y-7 80 y+7]);
end
% 上排为瞬时频差、角补偿与发布。下排是 425 帧同窗审核，时延只在测量端点补偿。
clone('S3_sensor',[180 112 310 214]); clone('Trend_408',[410 93 565 204]);
clone('Interval_425',[410 240 565 353]); clone('Receiver',[183 639 355 975]);
set_param([m '/Receiver/k212'],'Value','origin'); set_param([m '/Receiver/k637'],'Value','origin+425');
clone('Fusion',[1440 110 1610 374]);
f=[m '/Fusion']; pos=get_param([f '/JRefVal'],'Position');
delete_line(f,'JRefVal/1','JRef/1'); delete_block([f '/JRefVal']);
add_block('built-in/Inport',[f '/precision'],'Port','6','Position',pos);
line83(f,'precision/1','JRef/1');
clone('Harmonics',[1745 87 1895 242]); clone('Angle',[2000 56 2140 196]);
clone('Slopes',[2250 94 2390 238]); clone('Publish',[2260 380 2420 627]);
create('Phase_425',[410 405 565 503],{'az4_rad/1','phi2_rad/1'},@phase);
create('Align_t1',[675 227 832 520],{'Interval_425/1','Interval_425/2',...
    'Phase_425/1','Phase_425/2','Receiver/4'},@align);
create('Compare_pairs',[950 227 1120 575],{'Align_t1/1','Align_t1/2','Align_t1/3','Align_t1/4',...
    'Receiver/1','Receiver/2','Receiver/5','ref_t1/1'},@compare);
create('Separate',[1250 495 1410 784],{'Compare_pairs/1','Compare_pairs/2','Compare_pairs/3',...
    'Compare_pairs/4','Compare_pairs/5','Compare_pairs/6'},@decide);
create('Propagate',[1580 657 1750 964],{'Receiver/1','Receiver/2','Receiver/4','Receiver/5',...
    'Compare_pairs/1','Compare_pairs/2','Separate/1','Separate/2'},@predict);
join('Receiver',strcat(ins([4 5 7:11]),'/1'));
join('S3_sensor',{'az4_rad/1','s3_norm/1'});
for s={'Trend_408','Interval_425'}, join(s{1},{'S3_sensor/1','S3_sensor/2'}); end
add_block('built-in/Terminator',[m '/startup'],'Position',[604 326 624 346]); join('startup',{'Interval_425/3'});
join('Fusion',{'Trend_408/1','Trend_408/2','Trend_408/3','Propagate/1','Propagate/3','Propagate/2'});
join('Harmonics',{'az4_rad/1','phi2_rad/1','Fusion/1'});
join('Angle',{'raw_angle_rad/1','Harmonics/1','Harmonics/2'});
join('Slopes',{'Angle/1','Fusion/2'});
join('Publish',{'Angle/1','Fusion/2','Fusion/4','Slopes/3','Receiver/7'});
for tag={'Receiver/3','Receiver/6','Fusion/5','Harmonics/3'}
    name=strrep(tag{1},'/','_'); a=strsplit(tag{1},'/');
    ph=get_param([m '/' a{1}],'PortHandles'); q=get_param(ph.Outport(str2double(a{2})),'Position');
    add_block('built-in/Terminator',[m '/' name],'Position',[q(1)+25 q(2)-9 q(1)+43 q(2)+9],'ShowName','off');
    join(name,tag);
end
labels=strsplit(['held ready corrAng rate80 rate480 refUse angleValid dirValid gapLatched anglePublished ' ...
    'directionPublished accepted pair edge code weak evidence margin refNow precision allowed deltaRef']);
sources={'Fusion/1','Fusion/2','Angle/1','Slopes/1','Slopes/2','Fusion/3','Publish/1','Publish/2',...
    'Publish/3','Publish/4','Publish/5','Receiver/5','Compare_pairs/1','Separate/1','Separate/2',...
    'Separate/3','Separate/4','Separate/5','Propagate/1','Propagate/2','Propagate/3','Compare_pairs/2'};
xy=[1712 331;1712 374;2190 228;2490 117;2490 183;1712 415;2520 382;2520 439;2520 496;2520 553;...
    2520 610;497 852;1185 246;1490 467;1490 499;1490 637;1480 711;1480 758;1880 697;1880 762;1880 828;1185 278];
for k=1:numel(labels)
    x=xy(k,1); y=xy(k,2);
    add_block('built-in/Outport',[m '/' labels{k}],'Port',num2str(k),'Position',[x y-7 x+30 y+7]);
    if ismember(k,[3 13 14 15 22]),set_param([m '/' labels{k}],'NamePlacement','alternate');end
    line83(m,sources{k},[labels{k} '/1']);
end
add_block('built-in/Terminator',[m '/angle_stamp'],'Position',[2466 598 2482 614],'ShowName','off');
join('angle_stamp',{'Publish/6'});
set_param(m,'ZoomFactor','FitSystem'); save_system(m,fullfile(here,[m '.slx']));
    function clone(name,box)
        add_block([base '/' name],[m '/' name],'Position',box);
    end
    function join(name,signals)
        for j=1:numel(signals), line83(m,signals{j},[name '/' num2str(j)]); end
    end
    function create(name,box,signals,builder)
        sys=[m '/' name]; add_block('built-in/Subsystem',sys,'Position',box);
        builder(sys); join(name,signals);
    end
end

function phase(s)
% 从本体双倍相位得到区间平均频率投影。参考通道不参与。
io(s,{'az4','phi2'});
d=sum2(s,'dphase','phi2',delay(s,'start','phi2',425),'+-');
sn=trig(s,'sine',d,'sin'); cs=trig(s,'cosine',d,'cos');
a=op(s,'principal','Trigonometry',{sn,cs},'Operator','atan2');
w=gain(s,'to_mHz',a,'1700e3/(2*pi*425)');
c=trig(s,'projection',sum2(s,'angle','az4',con(s,'axis','axis4'),'+-'),'cos');
finish(s,{'cos4','w_mHz'},{c,w});
end

function align(s)
% 四个原生可变整数延迟，取测量端点同一时刻的值。无效期间限幅，避免读出历史之外的帧。
io(s,{'sumR','sumK','cos4','w_mHz','age'});
lag=op(s,'clamp','Saturate',{'age'},'LowerLimit','0','UpperLimit','20');
a={'sumR','sumK','cos4','w_mHz'};
for i=1:4
    a{i}=op(s,['history_' a{i}],'Delay',{a{i},lag},'DelayLengthSource','Input port','DelayLength','20');
end
finish(s,{'r','k','c','w'},{gain(s,'meanR',a{1},'1/425'),gain(s,'meanK',a{2},'1/425'),a{3},a{4}});
end

function compare(s)
% 将当前区间与上一合法区间相减，去除前一频差乘以几何变化项。
io(s,{'r','k','c','w','value','live','packet','t1'});
for tag={'r','k','c','w','value','t1'}
    a=tag{1}; b=['last_' a]; init='0'; if strcmp(a,'value'), init='50'; end
    mem(s,b,init); link(s,sel(s,['hold_' a],a,'packet',b),b,1);
end
mem(s,'prevLive','0'); link(s,'live','prevLive',1);
gap=sum2(s,'gap','t1','last_t1','+-');
pair=logic(s,'adjacent','AND',{'packet',cmp(s,'wasLive','prevLive',con(s,'one','1'),'=='),...
    cmp(s,'consecutive',gap,con(s,'period','425'),'==')});
j=sum2(s,'jump','value','last_value','+-');
dr=sum2(s,'dr','r','last_r','+-'); dk=sum2(s,'dk','k','last_k','+-');
dc=sum2(s,'dc','c','last_c','+-'); dw=sum2(s,'dw','w','last_w','+-');
df=sum2(s,'df','last_value',con(s,'nominal','50'),'+-');
sr=sum2(s,'S3_update',dr,mul(s,'sensitivity_drift',df,dk),'+-');
pr=sum2(s,'phase_update',dw,mul(s,'geometry_drift','last_value',dc),'+-');
finish(s,{'paired','delta','residual','sensitivity','projected','cos4'},...
    {pair,sel(s,'validJump',j,pair,con(s,'zero','0')),sr,'k',pr,'c'});
end

function decide(s)
% 假设区间分离且证据落入其中一个区间才能定类。无共模界时弱区拒判。
io(s,{'adjacent','j','sr','k','pr','c'});
zero=con(s,'zero','0'); one=con(s,'one','1');
absJ=mag(s,'amplitude','j'); absC=mag(s,'projection','c');
edge=logic(s,'candidate','AND',{'adjacent',cmp(s,'large',absJ,con(s,'threshold','jump'),'>=')});
weak=cmp(s,'blind',mag(s,'slope','k'),con(s,'kHi','thresholdK'),'<');
en=cmp(s,'on_axis',absC,con(s,'min_proj','minCos'),'>=');
b=con(s,'common','commonBound');
can=logic(s,'checked','AND',{en,cmp(s,'bounded',b,zero,'>=')});
use=logic(s,'observable','OR',{logic(s,'strong','NOT',{weak}),can});
zS=div83(s,'viaS3','sr',sel(s,'safeK',one,weak,'k'));
zP=div83(s,'viaPhase','pr',sel(s,'safeC','c',en,one));
z=sel(s,'estimate',sel(s,'ifProj',zP,en,zero),weak,zS);
bp=div83(s,'phaseBound',sum2(s,'effective',con(s,'noise','phaseFloor'),gain(s,'double',b,'2'),'++'),...
    sel(s,'safeAbsC',absC,en,one));
bound=sel(s,'bound',bp,weak,con(s,'s3Bound','boxBound'));
margin=sum2(s,'distance',absJ,gain(s,'diameter',bound,'2'),'+-');
check=logic(s,'test','AND',{edge,use});
ok=logic(s,'apart','AND',{check,cmp(s,'positive',margin,zero,'>')});
hitP=cmp(s,'motion',mag(s,'error',sum2(s,'res',z,'j','+-')),bound,'<=');
hitA=cmp(s,'ref',mag(s,'magnitude',z),bound,'<=');
cl=sel(s,'decision',one,hitP,sel(s,'phaseOnly',con(s,'minus','-1'),hitA,zero));
finish(s,{'event','class','weak','proof','separation'},...
    {edge,sel(s,'result',cl,ok,zero),logic(s,'weakEvent','AND',{edge,weak}),...
     sel(s,'onEvent',z,edge,zero),sel(s,'distanceOK',margin,check,zero)});
end

function predict(s)
% 对相邻平稳参考报文做有界外推。隔离时停止漂移率更新，重新捕获不跨断点。
io(s,{'value','live','age','packet','adjacent','j','event','decision'});
zero=con(s,'zero','0'); one=con(s,'one','1');
mem(s,'prevRate','0'); mem(s,'prevAllowed','0');
quiet=logic(s,'quiet','NOT',{'event'}); active=cmp(s,'valid','live',one,'==');
allow=logic(s,'usable','OR',{quiet,cmp(s,'physical','decision',one,'==')});
hold=sel(s,'hold',sel(s,'accept',one,allow,zero),'packet','prevAllowed');
pass=sel(s,'lease',hold,active,zero); link(s,pass,'prevAllowed',1);
learn=logic(s,'learn','AND',{'adjacent',quiet,cmp(s,'clean','prevAllowed',one,'==')});
step=gain(s,'update',sum2(s,'sum','j','prevRate','++'),'0.5');
v=op(s,'cap','Saturate',{step},'LowerLimit','-trendCap','UpperLimit','trendCap');
rate=sel(s,'stored',sel(s,'clock',sel(s,'smooth',v,learn,zero),'packet','prevRate'),active,zero);
link(s,rate,'prevRate',1);
h=gain(s,'ageInWindows',sum2(s,'ageFromMean','age',con(s,'half','212.5'),'++'),'1/425');
now=sum2(s,'now','value',mul(s,'advance',h,rate),'++');
sig=gain(s,'sigmaT',h,'dynamicSigma');
var=sum2(s,'variance',con(s,'initial','sigmaRef^2'),mul(s,'growth',sig,sig),'++');
finish(s,{'toNow','information','allowed'},{now,div83(s,'reciprocal',one,var),pass});
end

% 以下函数只在建图时运行。每次生成一个原生块，每条线均为单独标量。
function io(s,names)
for j=1:numel(names)
    add_block('built-in/Inport',[s '/' names{j}],'Port',num2str(j),'Position',[20 60*j 50 60*j+14]);
end
end
function finish(s,names,signals)
for j=1:numel(names)
    add_block('built-in/Outport',[s '/' names{j}],'Port',num2str(j),'Position',[1050 70*j 1080 70*j+14]);
    link(s,signals{j},names{j},1);
end
Simulink.BlockDiagram.arrangeSystem(s,'FullLayout','true'); set_param(s,'ZoomFactor','FitSystem');
end
function a=op(s,a,type,args,varargin)
i=numel(find_system(s,'SearchDepth',1,'Type','Block'));
x=130+floor(i/8)*118; y=55*mod(i,8)+15;
add_block(['built-in/' type],[s '/' a],'Position',[x y x+46 y+32],varargin{:});
for j=1:numel(args), link(s,args{j},a,j); end
end
function link(s,a,b,j)
line83(s,[a '/1'],[b '/' num2str(j)]);
end
function line83(s,a,b)
add_line(s,a,b,'autorouting','on');
end
function a=con(s,n,v)
a=op(s,n,'Constant',{},'Value',v,'SampleTime','1');
end
function a=sel(s,n,x,c,y)
a=op(s,n,'Switch',{x,c,y},'Criteria','u2 ~= 0');
end
function a=logic(s,n,kind,u)
a=op(s,n,'Logic',u,'Operator',kind,'Inputs',num2str(numel(u)));
end
function a=mul(s,n,x,y)
a=op(s,n,'Product',{x,y},'Inputs','**');
end
function a=div83(s,n,x,y)
a=op(s,n,'Product',{x,y},'Inputs','*/');
end
function a=sum2(s,n,x,y,kind)
a=op(s,n,'Sum',{x,y},'Inputs',kind);
end
function a=gain(s,n,x,g)
a=op(s,n,'Gain',{x},'Gain',g);
end
function a=cmp(s,n,x,y,kind)
a=op(s,n,'RelationalOperator',{x,y},'Operator',kind);
end
function a=trig(s,n,x,kind)
a=op(s,n,'Trigonometry',{x},'Operator',kind);
end
function a=mag(s,n,x)
a=op(s,n,'Abs',{x});
end
function a=delay(s,n,x,t)
a=op(s,n,'Delay',{x},'DelayLength',num2str(t),'InitialCondition','0');
end
function mem(s,n,v)
op(s,n,'UnitDelay',{},'InitialCondition',v,'SampleTime','1');
end
