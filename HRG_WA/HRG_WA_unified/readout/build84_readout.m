function build84_readout(project)
% 从第83号标量算术生成独立的第84号读出图。保留原图，保存后全部为本地原生块。
% 输入为14条独立标量，含独立鉴频器的测量值、有效位和零基右端点。每拍一帧。
here=fileparts(mfilename('fullpath'));if nargin<1,project=fileparts(fileparts(here));end
base='WA_Guard_Nav';m='WA_Guard_Nav84';p=wa84_params();
assert(~bdIsLoaded(base) && ~bdIsLoaded(m),'请先关闭同名模型');
load_system(fullfile(project,'HRG_WA_unified','readout',[base '.slx']));
g1=onCleanup(@()close_system(base,0)); %#ok<NASGU>
new_system(m);g2=onCleanup(@()close_system(m,0)); %#ok<NASGU>
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','20399',...
    'LoadExternalInput','off','SaveOutput','on','OutputSaveName','yout',...
    'SaveFormat','Dataset','ReturnWorkspaceOutputs','on',...
    'Description','第84号。1帧=1/1700 s。频差及独立共模单位 mHz。仅 angleValid 时使用本纪元相对角，跨纪元禁止拼接。');
src=get_param(base,'ModelWorkspace');dst=get_param(m,'ModelWorkspace');
for v=whos(src)'
    value=getVariable(src,v.name); assert(isscalar(value));assignin(dst,v.name,value);
end
for key=fieldnames(p)',assignin(dst,key{1},p.(key{1}));end
assignin(dst,'thresholdK',p.kHi);
% 顶层三条通路。上方趋势估计与角校正，中间双观测审核，下方接收与干净锚点。
ins={'az4_rad','s3_norm','phi2_rad','ref_df_mHz','ref_valid','raw_angle_rad',...
    'ref_strobe','ref_seq','ref_t0','ref_t1','source_status','common_mHz','common_valid','common_t1'};
ys=[126 179 342 730 780 32 830 880 930 980 1030 504 556 608];
for k=1:numel(ins)
    y=ys(k);add_block('built-in/Inport',[m '/' ins{k}],'Position',[35 y-7 65 y+7],'Port',num2str(k),'PortDimensions','1');
end
clone('S3_sensor',[164 109 290 205]); clone('Trend_408',[400 95 544 218]);
clone('Interval_425',[400 267 544 377]);clone('Phase_425',[400 418 544 525]);
clone('Align_t1',[665 264 815 534]);clone('Fusion',[1570 113 1740 367]);
set_param([m '/Fusion/FInRng'],'const','6+8*eps(56)');
clone('Harmonics',[1870 91 2020 238]);clone('Angle',[2140 62 2285 211]);
clone('Slopes',[2415 81 2555 233]);
node('Receiver',[188 707 378 1057],@build84_receiver);
node('Compare',[950 262 1128 600],@compare);
node('Common',[675 633 829 891],@common);
node('Separate',[1260 446 1436 790],@decide);
node('Anchor',[1570 600 1740 861],@anchor);
node('Forecast',[1910 620 2080 882],@predict);
node('Tensor',[1900 994 2070 1132],@tensor);
node('Epoch',[2450 406 2625 646],@epoch);
node('Direction',[2450 782 2625 1050],@direction);
join('S3_sensor',{'az4_rad/1','s3_norm/1'});
join('Receiver',strcat(ins([4 5 7:11]),'/1'));
join('Phase_425',{'az4_rad/1','phi2_rad/1'});
for s={'Trend_408','Interval_425'},join(s{1},{'S3_sensor/1','S3_sensor/2'});end
join('Align_t1',{'Interval_425/1','Interval_425/2','Phase_425/1','Phase_425/2','Receiver/4'});
join('Compare',{'Align_t1/1','Align_t1/2','Align_t1/3','Align_t1/4',...
    'Receiver/1','Receiver/2','Receiver/5','ref_t1/1','Anchor/2'});
join('Common',{'common_mHz/1','common_valid/1','common_t1/1','ref_t1/1','Receiver/5','Compare/1'});
join('Separate',{'Compare/1','Compare/2','Compare/3','Compare/4','Compare/5','Compare/6',...
    'Common/1','Common/2','Receiver/5'});
join('Anchor',{'Receiver/1','Receiver/2','Receiver/5','Separate/1','Separate/2','Compare/1'});
join('Forecast',{'Receiver/1','Receiver/2','Receiver/4','Receiver/5','Compare/1','Compare/2','Separate/1','Anchor/1'});
join('Tensor',{'Anchor/3'});
join('Fusion',{'Trend_408/1','Trend_408/2','Trend_408/3','Forecast/1','Anchor/1','Forecast/2'});
join('Harmonics',{'az4_rad/1','phi2_rad/1','Fusion/1'});join('Angle',{'raw_angle_rad/1','Harmonics/1','Harmonics/2'});
join('Slopes',{'Angle/1','Fusion/2'});
join('Epoch',{'Angle/1','Fusion/2','Fusion/5','Tensor/3'});
join('Direction',{'Slopes/3','Fusion/4','Tensor/3','Separate/1','Separate/2'});
for tag={'Receiver/3','Receiver/7','Interval_425/3','Harmonics/3'}
    name=strrep(tag{1},'/','_'); a=strsplit(tag{1},'/');
    ph=get_param([m '/' a{1}],'PortHandles'); q=get_param(ph.Outport(str2double(a{2})),'Position');
    add_block('built-in/Terminator',[m '/' name],'Position',[q(1)+25 q(2)-9 q(1)+43 q(2)+9],'ShowName','off');
    join(name,tag);
end
labels=strsplit(['held ready corrAng rate80 rate480 refUse angleValid dirValid epoch anglePublished '...
    'directionPublished accepted pair edge code weak evidence margin refNow precision allowed deltaRef '...
    'independent cleanAnchor restored angleBound blank kc ks rxCode calibrated']);
sources={'Fusion/1','Fusion/2','Angle/1','Slopes/1','Slopes/2','Fusion/3','Epoch/1','Direction/1',...
    'Epoch/2','Epoch/3','Direction/2','Receiver/5','Compare/1','Separate/1','Separate/2','Separate/3',...
    'Separate/4','Separate/5','Forecast/1','Forecast/2','Anchor/1','Compare/2','Common/1','Anchor/3',...
    'Anchor/4','Epoch/4','Direction/3','Tensor/1','Tensor/2','Receiver/6','Tensor/3'};
xy=[1850 307;1850 363;2350 278;2660 112;2660 169;1850 421;2730 424;2730 815;2730 485;2730 546;...
    2730 890;490 938;1195 265;1500 440;1500 498;1500 680;1500 740;1500 800;2195 689;2195 783;...
    1811 596;1195 323;919 702;1811 914;1811 970;2730 607;2730 965;2190 1000;2190 1066;490 1000;2190 1132];
for k=1:numel(labels)
    x=xy(k,1);y=xy(k,2);
    add_block('built-in/Outport',[m '/' labels{k}],'Port',num2str(k),'Position',[x y-7 x+30 y+7]);
    line83(m,sources{k},[labels{k} '/1']);
end
set_param(m,'ZoomFactor','FitSystem');save_system(m,fullfile(here,[m '.slx']));
    function clone(name,box)
        add_block([base '/' name],[m '/' name],'Position',box);
    end
    function node(name,box,builder)
        sys=[m '/' name];add_block('built-in/Subsystem',sys,'Position',box);builder(sys);
    end
    function join(name,signals)
        for j=1:numel(signals),line83(m,signals{j},[name '/' num2str(j)]);end
    end
end

function common(s)
% 两个相邻区间须同时有效，禁止把迟到的中心频率误当作当前测量。
io(s,{'cm','valid','stamp','endpoint','packet','pair'});
one=con(s,'one','1');zero=con(s,'zero','0');
v=logic(s,'aligned','AND',{cmp(s,'online','valid',one,'=='),...
    cmp(s,'inTime','stamp','endpoint','=='),cmp(s,'enabled',con(s,'mode','useCommon'),one,'=='),...
    cmp(s,'inRange',mag(s,'magnitude','cm'),con(s,'limit','900'),'<=')});
mem(s,'lastValid','0');mem(s,'priorCM','0');
link(s,sel(s,'sampleOK',sel(s,'bit',one,v,zero),'packet','lastValid'),'lastValid',1);
link(s,sel(s,'sampleCM','cm','packet','priorCM'),'priorCM',1);
ok=logic(s,'independent','AND',{'pair',v,cmp(s,'priorOK','lastValid',one,'==')});
d=gain(s,'doubleDelta',sum2(s,'change','cm','priorCM','+-'),'2');
finish(s,{'usable','correction'},{ok,d});
end

function anchor(s)
% 原始量在 Compare 内逐包更新。此处将信任状态单独锁存，掉线也不能把故障锚点洗白。
io(s,{'value','live','packet','event','class','pair'});
zero=con(s,'zero','0');one=con(s,'one','1');
mem(s,'lastClean','50');mem(s,'dirty','0');mem(s,'lastPass','0');
d=mag(s,'offset',sum2(s,'gap','value','lastClean','+-'));
near=cmp(s,'near',d,con(s,'step','jump'),'<');
center=cmp(s,'core',d,con(s,'band','phaseFloor'),'<=');
wasBad=cmp(s,'blocked','dirty',one,'==');
strobe=cmp(s,'accepted','packet',one,'==');
mem(s,'have','0');link(s,sel(s,'mark',one,strobe,'have'),'have',1);
resume=logic(s,'safeResume','OR',{'pair',near,cmp(s,'first','have',zero,'==')});
ret=logic(s,'returnEdge','AND',{'event',cmp(s,'withinBand',d,con(s,'recover','recoverBand'),'<=')});
back=logic(s,'recovered','AND',{strobe,wasBad,near,logic(s,'returnCue','OR',{ret,center})});
normal=logic(s,'normal','AND',{resume,cmp(s,'clean','dirty',zero,'=='),...
    logic(s,'physicalOrSmall','OR',{logic(s,'small','NOT',{'event'}),cmp(s,'physical','class',one,'==')})});
permit=logic(s,'permit','OR',{back,normal});
link(s,sel(s,'remember',sel(s,'toDirty',zero,permit,one),'packet','dirty'),'dirty',1);
x=sel(s,'nextClean','value',logic(s,'commit','AND',{strobe,permit}),'lastClean');
link(s,x,'lastClean',1);
v=sel(s,'sample',sel(s,'passed',one,permit,zero),'packet','lastPass');
pass=sel(s,'lease',v,'live',zero);link(s,pass,'lastPass',1);
finish(s,{'allowed','prior','current','restored'},{pass,'lastClean',x,back});
end

function tensor(s)
% 无迹二阶分裂张量的两个独立量。幅度可覆盖接收机全域，角度标定独立门控。
io(s,{'split'});
a=gain(s,'projectC','split','cos(axis4)');b=gain(s,'projectS','split','sin(axis4)');
valid=cmp(s,'calibration',mag(s,'distance',sum2(s,'centered','split',con(s,'nominal','50'),'+-')),con(s,'radius','6'),'<=');
finish(s,{'kc','ks','calibrated'},{a,b,valid});
end

function epoch(s)
% 相对角按纪元发布。误差界只对预设的真实速度上限成立，禁止把它当作传感器精度指标。
io(s,{'angle','ready','trusted','calibrated'});
z=con(s,'zero','0');one=con(s,'one','1');
for n={'prevWarm','runZ','validZ','epochZ','originZ','elapsedZ'},mem(s,n{1},'0');end
warm=logic(s,'warmed','OR',{cmp(s,'past','prevWarm',one,'=='),cmp(s,'started','ready',one,'==')});
link(s,sel(s,'holdWarm',one,warm,z),'prevWarm',1);
good=logic(s,'inside','AND',{'trusted','calibrated'});
run=sel(s,'length',sum2(s,'increment','runZ',one,'++'),good,z);link(s,run,'runZ',1);
av=logic(s,'valid','AND',{warm,cmp(s,'filled',run,con(s,'wait','epochWait'),'>=')});
new=logic(s,'begin','AND',{av,cmp(s,'wasOff','validZ',z,'==')});
link(s,sel(s,'holdValid',one,av,z),'validZ',1);
num=sel(s,'segment',sum2(s,'count','epochZ',one,'++'),new,'epochZ');link(s,num,'epochZ',1);
ref=sel(s,'base','angle',new,'originZ');link(s,ref,'originZ',1);
out=sel(s,'published',sum2(s,'relative','angle',ref,'+-'),av,z);
elapsed=sel(s,'duration',z,new,sum2(s,'tick','elapsedZ',one,'++'));link(s,elapsed,'elapsedZ',1);
bound=sum2(s,'triangle',mag(s,'absolute',out),gain(s,'travel',elapsed,'rateLimit/1700'),'++');
bd=sel(s,'onValid',sum2(s,'padding',bound,con(s,'roundoff','1e-15'),'++'),av,z);
finish(s,{'angleValid','epochID','angleOut','boundRad'},{av,num,out,bd});
end

function direction(s)
% 仅真实物理边沿触发一窗消隐。可选与前一窗同位置的合格方向再次确认。
io(s,{'direction','full','calibrated','event','class'});
one=con(s,'one','1');z=con(s,'zero','0');mode=con(s,'policy','dirPolicy');
start=logic(s,'pulse','AND',{'event',cmp(s,'physical','class',one,'==')});
mem(s,'remain','0');
left=sel(s,'blankTicks',con(s,'period','425'),start,'remain');
next=op(s,'limit','Saturate',{sum2(s,'dec',left,one,'+-')},'LowerLimit','0','UpperLimit','425');
link(s,next,'remain',1);
mute=logic(s,'masked','AND',{cmp(s,'active',mode,one,'>='),cmp(s,'inWindow',left,z,'>')});
use=logic(s,'eligible','AND',{'full','calibrated',logic(s,'pass','NOT',{mute})});
d=sel(s,'candidate','direction',use,z);prior=delay(s,'history',d,425);
ok=logic(s,'confirmed','OR',{cmp(s,'direct',mode,con(s,'confirmMode','2'),'<'),cmp(s,'same',d,prior,'==')});
v=logic(s,'valid','AND',{ok,cmp(s,'nonZero',d,z,'~=')});
finish(s,{'dirValid','published','blank'},{v,sel(s,'release',d,v,z),mute});
end

function compare(s)
% 将当前区间与上一合法区间相减，去除前一频差乘以几何变化项。
io(s,{'r','k','c','w','value','live','packet','t1','previousClean'});
for tag={'r','k','c','w','value','t1'}
    a=tag{1}; b=['last_' a]; init='0'; if strcmp(a,'value'), init='50'; end
    mem(s,b,init); link(s,sel(s,['hold_' a],a,'packet',b),b,1);
end
mem(s,'prevLive','0'); link(s,'live','prevLive',1);
gap=sum2(s,'gap','t1','last_t1','+-');
strobe=cmp(s,'accepted','packet',con(s,'high','1'),'==');
pair=logic(s,'adjacent','AND',{strobe,cmp(s,'wasLive','prevLive',con(s,'one','1'),'=='),...
    cmp(s,'consecutive',gap,con(s,'period','425'),'==')});
j=sum2(s,'jump','value','last_value','+-');
dr=sum2(s,'dr','r','last_r','+-'); dk=sum2(s,'dk','k','last_k','+-');
dc=sum2(s,'dc','c','last_c','+-'); dw=sum2(s,'dw','w','last_w','+-');
df=sum2(s,'df','previousClean',con(s,'nominal','50'),'+-');
sr=sum2(s,'S3_update',dr,mul(s,'sensitivity_drift',df,dk),'+-');
pr=sum2(s,'phase_update',dw,mul(s,'geometry_drift','previousClean',dc),'+-');
finish(s,{'paired','delta','residual','sensitivity','projected','cos4'},...
    {pair,sel(s,'validJump',j,pair,con(s,'zero','0')),sr,'k',pr,'c'});
end

function decide(s)
% 假设区间分离且证据落入其中一个区间才能定类。缺少同步独立测量时弱区拒判。
io(s,{'adjacent','j','sr','k','pr','c','independent','correction','packet'});
zero=con(s,'zero','0'); one=con(s,'one','1');
absJ=mag(s,'amplitude','j'); absC=mag(s,'projection','c');
edge=logic(s,'candidate','AND',{'adjacent',cmp(s,'large',absJ,con(s,'threshold','jump'),'>=')});
weak=cmp(s,'blind',mag(s,'slope','k'),con(s,'kHi','thresholdK'),'<');
en=cmp(s,'on_axis',absC,con(s,'min_proj','minCos'),'>=');
b=con(s,'common','commonError');
can=logic(s,'checked','AND',{en,'independent'});
use=logic(s,'observable','OR',{logic(s,'strong','NOT',{weak}),can});
% 非连续或未观测的 S3 差置零，不跨缺口外推。先前判决经独立寄存器反馈。
mem(s,'lastS','0');mem(s,'priorMotion','0');
raw=div83(s,'viaS3','sr',sel(s,'safeK',one,weak,'k'));
useS=logic(s,'pairStrong','AND',{'adjacent',logic(s,'enS','NOT',{weak})});
z0=sel(s,'currentS',raw,useS,zero);
link(s,sel(s,'keepS',z0,'packet','lastS'),'lastS',1);
mode=con(s,'inertiaMode','useInertia');
rev=cmp(s,'reversal',mul(s,'polarity',z0,'lastS'),zero,'<');
adaptive=logic(s,'returnEdge','AND',{cmp(s,'adaptive',mode,con(s,'two','2'),'=='),...
    cmp(s,'lastWasPhysical','priorMotion',one,'=='),rev});
lead=logic(s,'apply','OR',{cmp(s,'always',mode,one,'=='),adaptive});
cor=gain(s,'lead',sum2(s,'change',z0,'lastS','+-'),'inertia');
zS=sum2(s,'advance',z0,sel(s,'ifLead',cor,lead,zero),'++');
zP=div83(s,'viaPhase',sum2(s,'subtractCommon','pr','correction','++'),sel(s,'safeC','c',en,one));
z=sel(s,'estimate',sel(s,'ifProj',zP,can,zero),weak,zS);
bp=div83(s,'phaseBound',sum2(s,'effective',con(s,'noise','phaseFloor'),gain(s,'double',b,'2'),'++'),...
    sel(s,'safeAbsC',absC,en,one));
bound=sel(s,'bound',bp,weak,con(s,'s3Bound','boxBound'));
margin=sum2(s,'distance',absJ,gain(s,'diameter',bound,'2'),'+-');
check=logic(s,'test','AND',{edge,use});
ok=logic(s,'apart','AND',{check,cmp(s,'positive',margin,zero,'>')});
hitP=cmp(s,'motion',mag(s,'error',sum2(s,'res',z,'j','+-')),bound,'<=');
hitA=cmp(s,'ref',mag(s,'magnitude',z),bound,'<=');
cl=sel(s,'decision',one,hitP,sel(s,'phaseOnly',con(s,'minus','-1'),hitA,zero));
result=sel(s,'result',cl,ok,zero);
hit=cmp(s,'positiveClass',result,one,'==');
link(s,sel(s,'keepMotion',sel(s,'motionBit',one,hit,zero),'packet','priorMotion'),'priorMotion',1);
finish(s,{'event','class','weak','proof','separation'},...
    {edge,result,logic(s,'weakEvent','AND',{edge,weak}),...
     sel(s,'onEvent',z,edge,zero),sel(s,'distanceOK',margin,check,zero)});
end

function predict(s)
% 到达后只从连续可信区间拟合漂移率。外推与降权独立消融。
io(s,{'value','live','age','packet','adjacent','j','event','pass'});
zero=con(s,'zero','0');one=con(s,'one','1');
mem(s,'prevRate','0');mem(s,'prevAllowed','0');link(s,'pass','prevAllowed',1);
quiet=logic(s,'quiet','NOT',{'event'});active=cmp(s,'valid','live',one,'==');
learn=logic(s,'learn','AND',{'adjacent',quiet,cmp(s,'clean','prevAllowed',one,'=='),cmp(s,'newOK','pass',one,'==')});
step=gain(s,'update',sum2(s,'sum','j','prevRate','++'),'0.5');
v=op(s,'cap','Saturate',{step},'LowerLimit','-trendCap','UpperLimit','trendCap');
rate=sel(s,'stored',sel(s,'clock',sel(s,'smooth',v,learn,zero),'packet','prevRate'),active,zero);
link(s,rate,'prevRate',1);
h=gain(s,'ageInWindows',sum2(s,'ageFromMean','age',con(s,'half','212.5'),'++'),'1/425');
now=sum2(s,'now','value',mul(s,'advance',h,gain(s,'forecast',rate,'useTrend')),'++');
sig=gain(s,'sigmaT',h,'dynamicSigma*useAge');
var=sum2(s,'variance',con(s,'initial','sigmaRef^2'),mul(s,'growth',sig,sig),'++');
finish(s,{'toNow','information'},{now,div83(s,'reciprocal',one,var)});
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
