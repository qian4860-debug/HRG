function build84c_readout(project)
% 从第84号冻结图生成第三阶段读出图，增加共模健康门、局部小事件和方向自适应恢复与主动自检。保留原图，保存后全部为本地原生块。
% 输入为17条独立标量，含独立鉴频器的测量值、有效位和零基右端点。每拍一帧。
here=fileparts(mfilename('fullpath'));if nargin<1,project=fileparts(fileparts(here));end
base='WA_Guard_Nav84';m='WA_Guard_Nav84C';p=wa84c_params();
assert(~bdIsLoaded(base) && ~bdIsLoaded(m),'请先关闭同名模型');
load_system(fullfile(project,'HRG_WA_unified','readout',[base '.slx']));
g1=onCleanup(@()close_system(base,0)); %#ok<NASGU>
new_system(m);g2=onCleanup(@()close_system(m,0)); %#ok<NASGU>
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','20399',...
    'LoadExternalInput','off','SaveOutput','on','OutputSaveName','yout',...
    'SaveFormat','Dataset','ReturnWorkspaceOutputs','on',...
    'Description','第84号第三阶段。1帧=1/1700 s。频差及独立共模单位 mHz。仅 angleValid 时使用本纪元相对角，跨纪元禁止拼接。');
src=get_param(base,'ModelWorkspace');dst=get_param(m,'ModelWorkspace');
for v=whos(src)'
    value=getVariable(src,v.name); assert(isscalar(value));assignin(dst,v.name,value);
end
for key=fieldnames(p)',assignin(dst,key{1},p.(key{1}));end
assignin(dst,'thresholdK',p.kHi);
% 顶层三条通路。上方趋势估计与角校正，中间双观测审核，下方接收与干净锚点。
ins={'az4_rad','s3_norm','phi2_rad','ref_df_mHz','ref_valid','raw_angle_rad',...
    'ref_strobe','ref_seq','ref_t0','ref_t1','source_status','common_mHz','common_valid','common_t1',...
    'cm_count','cm_challenge_mHz','cm_response_mHz'};
ys=[126 179 342 730 780 32 830 880 930 980 1030 432 480 528 576 624 672];
for k=1:numel(ins)
    y=ys(k);add_block('built-in/Inport',[m '/' ins{k}],'Position',[35 y-7 65 y+7],'Port',num2str(k),'PortDimensions','1');
end
clone('S3_sensor',[164 109 290 205]); clone('Trend_408',[400 95 544 218]);
clone('Interval_425',[400 267 544 377]);clone('Phase_425',[400 418 544 525]);
clone('Align_t1',[665 264 815 534]);clone('Fusion',[1570 113 1740 367]);
set_param([m '/Fusion/FInRng'],'const','6+8*eps(56)');
clone('Harmonics',[1870 91 2020 238]);clone('Angle',[2140 62 2285 211]);
clone('Slopes',[2415 81 2555 233]);
clone('Receiver',[188 707 378 1057]);
clone('Compare',[950 262 1128 600]);
clone('Common',[675 633 829 891]);
node('Separate',[1260 425 1436 904],@decide);
node('Anchor',[1570 600 1740 921],@anchor);
clone('Forecast',[1910 620 2080 882]);
clone('Tensor',[1900 994 2070 1132]);
clone('Epoch',[2450 406 2625 646]);
node('Direction',[2450 782 2625 1050],@build84c_direction);
node('Health',[413 410 563 701],@build84c_health);
join('S3_sensor',{'az4_rad/1','s3_norm/1'});
join('Receiver',strcat(ins([4 5 7:11]),'/1'));
join('Phase_425',{'az4_rad/1','phi2_rad/1'});
for s={'Trend_408','Interval_425'},join(s{1},{'S3_sensor/1','S3_sensor/2'});end
join('Align_t1',{'Interval_425/1','Interval_425/2','Phase_425/1','Phase_425/2','Receiver/4'});
join('Compare',{'Align_t1/1','Align_t1/2','Align_t1/3','Align_t1/4',...
    'Receiver/1','Receiver/2','Receiver/5','ref_t1/1','Anchor/2'});
join('Health',{'common_mHz/1','common_valid/1','common_t1/1','Receiver/5','ref_t1/1',...
    'cm_count/1','cm_challenge_mHz/1','cm_response_mHz/1'});
join('Common',{'common_mHz/1','Health/1','common_t1/1','ref_t1/1','Receiver/5','Compare/1'});
join('Separate',{'Compare/1','Compare/2','Compare/3','Compare/4','Compare/5','Compare/6',...
    'Common/1','Common/2','Receiver/5','Anchor/5'});
join('Anchor',{'Receiver/1','Receiver/2','Receiver/5','Separate/1','Separate/2','Compare/1','Separate/6','Separate/8'});
join('Forecast',{'Receiver/1','Receiver/2','Receiver/4','Receiver/5','Compare/1','Compare/2','Separate/1','Anchor/1'});
join('Tensor',{'Anchor/3'});
join('Fusion',{'Trend_408/1','Trend_408/2','Trend_408/3','Forecast/1','Anchor/1','Forecast/2'});
join('Harmonics',{'az4_rad/1','phi2_rad/1','Fusion/1'});join('Angle',{'raw_angle_rad/1','Harmonics/1','Harmonics/2'});
join('Slopes',{'Angle/1','Fusion/2'});
join('Epoch',{'Angle/1','Fusion/2','Fusion/5','Tensor/3'});
join('Direction',{'Slopes/3','Fusion/4','Tensor/3','Separate/1','Separate/2','Slopes/1','Slopes/2',...
    'Separate/6','Common/1','Separate/5'});
for tag={'Receiver/3','Receiver/7','Interval_425/3','Harmonics/3'}
    name=strrep(tag{1},'/','_'); a=strsplit(tag{1},'/');
    ph=get_param([m '/' a{1}],'PortHandles'); q=get_param(ph.Outport(str2double(a{2})),'Position');
    add_block('built-in/Terminator',[m '/' name],'Position',[q(1)+25 q(2)-9 q(1)+43 q(2)+9],'ShowName','off');
    join(name,tag);
end
labels=strsplit(['held ready corrAng rate80 rate480 refUse angleValid dirValid epoch anglePublished '...
    'directionPublished accepted pair edge code weak evidence margin refNow precision allowed deltaRef '...
    'independent cleanAnchor restored angleBound blank kc ks rxCode calibrated cmHealthy cmReason smallEdge innovation localDrift']);
sources={'Fusion/1','Fusion/2','Angle/1','Slopes/1','Slopes/2','Fusion/3','Epoch/1','Direction/1',...
    'Epoch/2','Epoch/3','Direction/2','Receiver/5','Compare/1','Separate/1','Separate/2','Separate/3',...
    'Separate/4','Separate/5','Forecast/1','Forecast/2','Anchor/1','Compare/2','Common/1','Anchor/3',...
    'Anchor/4','Epoch/4','Direction/3','Tensor/1','Tensor/2','Receiver/6','Tensor/3','Health/1','Health/2','Separate/6','Separate/7','Separate/8'};
xy=[1850 307;1850 363;2350 278;2660 112;2660 169;1850 421;2730 424;2730 815;2730 485;2730 546;...
    2730 890;490 938;1195 265;1500 440;1500 498;1500 680;1500 740;1500 800;2195 689;2195 783;...
    1811 596;1195 323;919 702;1811 914;1811 970;2730 607;2730 965;2190 1000;2190 1066;490 1000;2190 1132;609 475;609 574;1495 855;1495 900;1495 949];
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

function anchor(s)
% 原始量在 Compare 内逐包更新。此处将信任状态单独锁存，掉线也不能把故障锚点洗白。
io(s,{'value','live','packet','event','class','pair','small','localTrend'});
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
% 短异常进入隔离时冻结此前的局部斜率，下一报文按干净基点外推两步。
mem(s,'shortLatch','0');mem(s,'incrementZ','0');mem(s,'predZ','0');
lock=cmp(s,'shortLocked','shortLatch',one,'==');
% 第一阶段外推不动。短事件隔离时限制相对干净锚点的累计预测量。
delta=op(s,'predictionCap','Saturate',{sum2(s,'predictionDistance','predZ','lastClean','+-')},...
    'UpperLimit','maxCoast','LowerLimit','-maxCoast');
forecast=sum2(s,'boundedPrediction','lastClean',delta,'++');
fits=cmp(s,'nearProjection',mag(s,'shortError',sum2(s,'predErr','value',forecast,'+-')),con(s,'shortBand','shortBack'),'<=');
cue=logic(s,'ordinaryCue','OR',{ret,center});
back=logic(s,'recovered','AND',{strobe,wasBad,near,sel(s,'returnCue',fits,lock,cue)});
normal=logic(s,'normal','AND',{resume,cmp(s,'clean','dirty',zero,'=='),...
    logic(s,'physicalOrSmall','OR',{logic(s,'noEvent','NOT',{'event'}),cmp(s,'physical','class',one,'==')})});
permit=logic(s,'permit','OR',{back,normal});
enter=logic(s,'startSmall','AND',{'small',cmp(s,'wasClean','dirty',zero,'==')});
state=sel(s,'lockNext',zero,permit,sel(s,'start',one,enter,'shortLatch'));
link(s,sel(s,'keepLock',state,strobe,'shortLatch'),'shortLatch',1);
step=sel(s,'stepAtFault', 'localTrend',enter,'incrementZ');
link(s,sel(s,'commitStep',step,strobe,'incrementZ'),'incrementZ',1);
init=sum2(s,'project','lastClean',gain(s,'twoStep','localTrend','2'),'++');
advance=sum2(s,'advance','predZ','incrementZ','++');
next=sel(s,'forecast',init,enter,sel(s,'coast',advance,lock,zero));
link(s,sel(s,'holdPred',next,strobe,'predZ'),'predZ',1);
link(s,sel(s,'remember',sel(s,'toDirty',zero,permit,one),'packet','dirty'),'dirty',1);
x=sel(s,'nextClean','value',logic(s,'commit','AND',{strobe,permit}),'lastClean');
link(s,x,'lastClean',1);
v=sel(s,'sample',sel(s,'passed',one,permit,zero),'packet','lastPass');
pass=sel(s,'lease',v,'live',zero);link(s,pass,'lastPass',1);
finish(s,{'allowed','prior','current','restored','previousDirty'},{pass,'lastClean',x,back,'dirty'});
end

function decide(s)
% 假设区间分离且证据落入其中一个区间才能定类。缺少同步独立测量时弱区拒判。
io(s,{'adjacent','j','sr','k','pr','c','independent','correction','packet','dirty'});
zero=con(s,'zero','0'); one=con(s,'one','1');
absJ=mag(s,'amplitude','j'); absC=mag(s,'projection','c');
major=logic(s,'candidate','AND',{'adjacent',cmp(s,'large',absJ,con(s,'threshold','jump'),'>=')});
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
zp=sel(s,'ifProj',zP,can,zero);
rawZ=sel(s,'rawProof',zp,weak,z0);
module=[s '/ShortPulse'];add_block('built-in/Subsystem',module,'Position',[700 900 885 1130]);
shortPulse(module);
args={'packet','adjacent','j',rawZ,use,major,'dirty',weak,'independent'};
for i=1:numel(args),link(s,args{i},'ShortPulse',i);end
for i=1:5
    a=['branch' num2str(i)];
    if i==1,ty='boolean';else,ty='double';end
    op(s,a,'DataTypeConversion',{},'OutDataTypeStr',ty);
    line83(s,['ShortPulse/' num2str(i)],[a '/1']);
end
minor='branch1';edge=logic(s,'combined','OR',{major,minor});
z=sel(s,'estimate',zp,weak,sel(s,'rawIfShort',z0,minor,zS));
bp=div83(s,'phaseBound',sum2(s,'effective',con(s,'noise','phaseFloor'),gain(s,'double',b,'2'),'++'),...
    sel(s,'safeAbsC',absC,en,one));
bound=sel(s,'bound',bp,weak,con(s,'s3Bound','boxBound'));
margin=sum2(s,'distance',absJ,gain(s,'diameter',bound,'2'),'+-');
check=logic(s,'test','AND',{major,use});
ok=logic(s,'apart','AND',{check,cmp(s,'positive',margin,zero,'>')});
hitP=cmp(s,'motion',mag(s,'error',sum2(s,'res',z,'j','+-')),bound,'<=');
hitA=cmp(s,'ref',mag(s,'magnitude',z),bound,'<=');
cl=sel(s,'decision',one,hitP,sel(s,'phaseOnly',con(s,'minus','-1'),hitA,zero));
result=sel(s,'result','branch2',minor,sel(s,'normal',cl,ok,zero));
hit=cmp(s,'positiveClass',result,one,'==');
link(s,sel(s,'keepMotion',sel(s,'motionBit',one,hit,zero),'packet','priorMotion'),'priorMotion',1);
finish(s,{'event','class','weak','proof','separation','minor','residualRef','drift'},...
    {edge,result,logic(s,'weakEvent','AND',{edge,weak}),...
     sel(s,'onEvent',z,edge,zero),sel(s,'shortMargin','branch3',minor,sel(s,'distanceOK',margin,check,zero)),minor,'branch4','branch5'});
end

function shortPulse(s)
% 仅在报文时钟上学习局部斜率。比较两个候选残差，独立观测不可用时允许告警但保留拒判。
io(s,{'packet','pair','j','qRaw','observable','large','dirty','weak','hasPair'});
z=con(s,'zero','0');one=con(s,'one','1');six=con(s,'six','6');
for f={'slope','count','mute'},mem(s,f{1},'0');end
x=sum2(s,'innovation','j','slope','+-');q=sum2(s,'sensor','qRaw','slope','+-');
ax=mag(s,'absJ',x);aq=mag(s,'absQ',q);awake=cmp(s,'awake','mute',z,'==');
joint=logic(s,'joint','AND',{'observable',cmp(s,'xMin',ax,con(s,'low','smallAssist'),'>='),...
    cmp(s,'qMin',aq,con(s,'minQ','corrob'),'>='),cmp(s,'same',mul(s,'polarity',x,q),z,'>')});
mem(s,'previousX','0');
smooth=sum2(s,'weighted',x,gain(s,'previousWeight','previousX','.75'),'++');
threshold=cmp(s,'strongRef',mag(s,'smoothed',smooth),con(s,'threshold','smallTrigger'),'>=');
% 四抽头抑制差分相位噪声。历史更新必须经过当前安静门，缺口、隔离和触发均清空。
mem(s,'twoBack','0');mem(s,'threeBack','0');mem(s,'goodRun','0');
fir1=sum2(s,'weighted1',x,gain(s,'w1','previousX','1.21875'),'++');
fir2=sum2(s,'weighted2',fir1,gain(s,'w2','twoBack','.921875'),'++');
fir3=sum2(s,'weighted3',fir2,gain(s,'w3','threeBack','.40625'),'++');
full=logic(s,'complete','AND',{cmp(s,'historyOK','goodRun',con(s,'three','3'),'>='),...
    cmp(s,'moderate',mag(s,'absTrend','slope'),con(s,'trendLimit','.05'),'<=')});
level4=logic(s,'above4','AND',{cmp(s,'minimumX',ax,con(s,'lower4','floor4'),'>='),...
    cmp(s,'abs4',mag(s,'whitened',fir3),con(s,'upper4','smooth4'),'>='),...
    cmp(s,'support',mul(s,'polarity4',fir3,x),z,'>')});
byRef=sel(s,'byRef',level4,full,logic(s,'level','AND',{threshold,'xMin'}));
cross=logic(s,'trigger','OR',{joint,byRef});
mem(s,'equipped','0');
armed=logic(s,'provisioned','OR',{'hasPair',cmp(s,'seenPair','equipped',one,'==')});
link(s,sel(s,'persist',one,armed,z),'equipped',1);
small=logic(s,'small','AND',{'pair',armed,awake,cmp(s,'warm','count',six,'>='),...
    cmp(s,'on',con(s,'enable','useSmall'),one,'=='),logic(s,'below','NOT',{'large'}),cross});
res=mag(s,'fit',sum2(s,'difference',q,x,'+-'));
dist=sum2(s,'preference',aq,res,'+-');
margin=sum2(s,'margin',mag(s,'delta',dist),con(s,'sep','smallMargin'),'+-');
ok=logic(s,'gate','AND',{small,'observable'});
valid=logic(s,'accept','AND',{ok,cmp(s,'closer',margin,z,'>'),...
    cmp(s,'fits',op(s,'best','MinMax',{res,aq},'Function','min','Inputs','2'),con(s,'cap','smallFit'),'<=')});
weakScore=sel(s,'assign',sel(s,'sign',one,cmp(s,'physical',dist,z,'>'),con(s,'negative','-1')),valid,z);
learn=logic(s,'learn','AND',{awake,cmp(s,'clean','dirty',z,'=='),logic(s,'noLarge','NOT',{'large'}),logic(s,'noMinor','NOT',{small})});
take=logic(s,'capture','AND',{'pair',learn});
link(s,sel(s,'sampleX',sel(s,'xValue',x,take,z),'packet','previousX'),'previousX',1);
num=op(s,'keepThree','Saturate',{sum2(s,'incRun','goodRun',one,'++')},'UpperLimit','3','LowerLimit','0');
for f={'twoBack','threeBack','goodRun'}
    switch f{1}
        case 'twoBack',source='previousX';
        case 'threeBack',source='twoBack';
        case 'goodRun',source=num;
    end
    value=sel(s,[f{1} 'Value'],source,take,z);
    link(s,sel(s,[f{1} 'Next'],value,'packet',f{1}),f{1},1);
end
inc=sum2(s,'increment','slope',gain(s,'quarter',x,'.25'),'++');
% 强区独立 S3 窄脉冲判据。低残差与受惯性影响的同向比例带分开。
lo=op(s,'minimum','MinMax',{con(s,'noise','0.07'),gain(s,'attenuation',ax,'.25')},'Function','max','Inputs','2');
diffLo=sum2(s,'above',aq,lo,'+-');diffHi=sum2(s,'belowLimit',gain(s,'tail',ax,'2.5'),aq,'+-');
m=op(s,'limits','MinMax',{diffLo,diffHi},'Function','min','Inputs','2');
floor=sum2(s,'quietBand',con(s,'epsilon','.04'),aq,'+-');
quiet=cmp(s,'quiet',floor,z,'>=');
strongProof=logic(s,'confirm','AND',{'same',cmp(s,'inBand',m,z,'>')});
strongCode=sel(s,'strongResult',con(s,'minusOne','-1'),quiet,sel(s,'ifFit',one,strongProof,z));
score=sel(s,'combined',weakScore,'weak',strongCode);
bounded=sel(s,'selectMargin',margin,'weak',sel(s,'sMargin',floor,quiet,m));
step=op(s,'bounded','Saturate',{inc},'UpperLimit','trendCap','LowerLimit','-trendCap');
rate=sel(s,'rate',step,learn,'slope');
cnt=op(s,'len','Saturate',{sum2(s,'plus','count',one,'++')},'UpperLimit','6','LowerLimit','0');
dec=op(s,'reduce','Saturate',{sum2(s,'minus','mute',one,'+-')},'UpperLimit','2','LowerLimit','0');
left=sel(s,'left',con(s,'two','2'),'large',dec);
state={'slope','count','mute'};next={rate,cnt,left};
for i=1:3
    st=state{i};val=sel(s,[st 'Next'],next{i},'pair',z);
    link(s,sel(s,[st 'Update'],val,'packet',st),st,1);
end
finish(s,{'event','class','marginOut','innovationOut','localDrift'},...
    {small,score,sel(s,'reported',bounded,ok,z),sel(s,'dx',x,'pair',z),sel(s,'drift','slope','pair',z)});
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
