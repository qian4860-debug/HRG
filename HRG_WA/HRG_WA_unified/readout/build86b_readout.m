function build86b_readout(project)
% 生成第86号第二阶段完整原生标量读出与防护模型 WA_Guard_Nav86B.slx（26入44出，零总线/零黑盒）。
% 1. 集成 WA86B_TriWitness (Layer-2 正交第三物理域旁证三源共同污染检测与动态上界)；
% 2. 集成固定9抽头(K=4,M=8)伸缩累积相位创新(+5.74 dB SNR)与解耦首包审慎保持(cautionHold)；
% 3. 集成 Layer-1 同相抵消守卫，无第三传感器时亦 8/8 拦截 shared 共同污染反例。
here=fileparts(mfilename('fullpath'));
if nargin<1,project=fileparts(fileparts(here));end
base='WA_Guard_Nav84C';m='WA_Guard_Nav86B';p=wa86b_params();
assert(~bdIsLoaded(base) && ~bdIsLoaded(m),'请先关闭同名模型');
load_system(fullfile(project,'HRG_WA_unified','readout',[base '.slx']));
g1=onCleanup(@()close_system(base,0)); %#ok<NASGU>
new_system(m);g2=onCleanup(@()close_system(m,0)); %#ok<NASGU>
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','20399',...
    'LoadExternalInput','off','SaveOutput','on','OutputSaveName','yout',...
    'SaveFormat','Dataset','ReturnWorkspaceOutputs','on','AlgebraicLoopMsg','error',...
    'Description','第86B号增强读出与防护。1帧=1/1700 s。含伸缩累积相位、首包审慎保持及双层三源共同失效防护。');
src=get_param(base,'ModelWorkspace');dst=get_param(m,'ModelWorkspace');
for v=whos(src)'
    val=getVariable(src,v.name);assert(isscalar(val));assignin(dst,v.name,val);
end
for key=fieldnames(p)',assignin(dst,key{1},p.(key{1}));end
assignin(dst,'thresholdK',p.kHi);

ins={'az4_rad','s3_norm','phi2_rad','ref_df_mHz','ref_valid','raw_angle_rad',...
    'ref_strobe','ref_seq','ref_t0','ref_t1','source_status','common_mHz','common_valid','common_t1',...
    'cm_count','cm_challenge_mHz','cm_response_mHz',...
    'witness_mHz','witness_valid','witness_t1','witness_budget_mHz','witness_budget_phase_mHz',...
    'aux3_mHz','aux3_valid','aux3_t1','aux3_budget_mHz'};
for k=1:numel(ins)
    y=40*k;
    add_block('built-in/Inport',[m '/' ins{k}],'Position',[35 y-7 65 y+7],'Port',num2str(k),'PortDimensions','1');
end

% 复用 84C 已验真的前端、接收机、健康门、滤波与历元/方向子系统
clone('S3_sensor',[180 80 300 170]);clone('Trend_408',[400 80 540 190]);
clone('Interval_425',[400 230 540 340]);clone('Phase_425',[400 380 540 480]);
clone('Align_t1',[660 230 810 490]);clone('Fusion',[1620 90 1780 340]);
clone('Harmonics',[1900 80 2040 220]);clone('Angle',[2150 60 2290 200]);
clone('Slopes',[2410 70 2550 220]);clone('Receiver',[180 620 370 960]);
clone('Compare',[930 220 1110 560]);clone('Common',[660 560 820 820]);
clone('Forecast',[1940 580 2110 840]);clone('Tensor',[1940 940 2110 1080]);
clone('Epoch',[2440 380 2620 620]);clone('Direction',[2440 740 2620 1010]);
clone('Health',[400 520 550 800]);

% 新增 86B 原生子系统：WitnessGate + Bound86B + Separate86B + Anchor86B
gTop=plant83Graph(m);
gTop.sub('WitnessGate',@witnessGate86b);set_param([m '/WitnessGate'],'Position',[660 920 820 1080]);
gTop.sub('Bound86B',@bound86b_graph,1);set_param([m '/Bound86B'],'Position',[930 900 1110 1200]);
node('Separate',[1260 360 1460 960],@decide86b);
node('Anchor',[1620 560 1800 920],@anchor86b);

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
join('WitnessGate',{'Health/1','witness_valid/1','witness_t1/1','ref_t1/1'});
join('Bound86B',{'common_mHz/1','witness_mHz/1','WitnessGate/1','Receiver/5','ref_t1/1','witness_budget_mHz/1',...
    'aux3_mHz/1','aux3_valid/1','aux3_t1/1','aux3_budget_mHz/1'});
join('Separate',{'Compare/1','Compare/2','Compare/3','Compare/4','Compare/5','Compare/6',...
    'Common/1','Common/2','Receiver/5','Anchor/5',...
    'Bound86B/1','Bound86B/2','Bound86B/5','Bound86B/6',...
    'Receiver/1','Receiver/2','Align_t1/4','common_mHz/1','witness_mHz/1','witness_budget_phase_mHz/1',...
    'Anchor/2','Anchor/6','Anchor/7'});
join('Anchor',{'Receiver/1','Receiver/2','Receiver/5','Separate/1','Separate/2','Compare/1',...
    'Separate/6','Separate/8','Separate/10'});
join('Forecast',{'Receiver/1','Receiver/2','Receiver/4','Receiver/5','Compare/1','Compare/2','Separate/1','Anchor/1'});
join('Tensor',{'Anchor/3'});
join('Fusion',{'Trend_408/1','Trend_408/2','Trend_408/3','Forecast/1','Anchor/1','Forecast/2'});
join('Harmonics',{'az4_rad/1','phi2_rad/1','Fusion/1'});
join('Angle',{'raw_angle_rad/1','Harmonics/1','Harmonics/2'});
join('Slopes',{'Angle/1','Fusion/2'});
join('Epoch',{'Angle/1','Fusion/2','Fusion/5','Tensor/3'});
join('Direction',{'Slopes/3','Fusion/4','Tensor/3','Separate/1','Separate/2','Slopes/1','Slopes/2',...
    'Separate/6','Common/1','Separate/5'});

for tag={'Receiver/3','Receiver/7','Interval_425/3','Harmonics/3'}
    name=strrep(tag{1},'/','_');a=strsplit(tag{1},'/');
    ph=get_param([m '/' a{1}],'PortHandles');q=get_param(ph.Outport(str2double(a{2})),'Position');
    add_block('built-in/Terminator',[m '/' name],'Position',[q(1)+25 q(2)-9 q(1)+43 q(2)+9],'ShowName','off');
    join(name,tag);
end

labels=strsplit(['held ready corrAng rate80 rate480 refUse angleValid dirValid epoch anglePublished '...
    'directionPublished accepted pair edge code weak evidence margin refNow precision allowed deltaRef '...
    'independent cleanAnchor restored angleBound blank kc ks rxCode calibrated cmHealthy cmReason smallEdge '...
    'innovation localDrift U_mHz bound_usable bound_residual_mHz bound_reason jointFault cautionHold eP_ref_mHz U_phase_mHz']);
sources={'Fusion/1','Fusion/2','Angle/1','Slopes/1','Slopes/2','Fusion/3','Epoch/1','Direction/1',...
    'Epoch/2','Epoch/3','Direction/2','Receiver/5','Compare/1','Separate/1','Separate/2','Separate/3',...
    'Separate/4','Separate/5','Forecast/1','Forecast/2','Anchor/1','Compare/2','Common/1','Anchor/3',...
    'Anchor/4','Epoch/4','Direction/3','Tensor/1','Tensor/2','Receiver/6','Tensor/3','Health/1','Health/2','Separate/6',...
    'Separate/7','Separate/8','Bound86B/1','Bound86B/2','Bound86B/3','Bound86B/4','Separate/9','Separate/10','Separate/11','Separate/12'};
for k=1:numel(labels)
    add_block('built-in/Outport',[m '/' labels{k}],'Port',num2str(k),'Position',[2780 35*k 2810 35*k+14]);
    line83(m,sources{k},[labels{k} '/1']);
end
set_param(m,'ZoomFactor','FitSystem');
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(here,[m '.slx']));
fprintf('Built %s.slx\n',m);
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

function witnessGate86b(g)
g.input({'health','valid','witness_t1','ref_t1'});
g.constant('One',1);
g.op('RelationalOperator','Live',{'valid','One'},'Operator','==');
g.op('RelationalOperator','Sync',{'witness_t1','ref_t1'},'Operator','==');
g.op('RelationalOperator','Fresh',{'health','One'},'Operator','==');
g.op('Logic','Both',{'Fresh','Live','Sync'},'Operator','AND','Inputs','3');
g.op('DataTypeConversion','Bit',{'Both'},'OutDataTypeStr','double');
g.output({'validPair'},{'Bit'});
end

function anchor86b(s)
% 第86B号洁净锚点与解耦首包审慎保持子系统。
% cautionHold 仅阻断本包 allowed 与 lastClean 覆写，不将链路置为 dirty，不污染后续包。
io(s,{'value','live','packet','event','class','pair','small','localTrend','caution'});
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
mem(s,'shortLatch','0');mem(s,'incrementZ','0');mem(s,'predZ','0');
lock=cmp(s,'shortLocked','shortLatch',one,'==');
delta=op(s,'predictionCap','Saturate',{sum2(s,'predictionDistance','predZ','lastClean','+-')},...
    'UpperLimit','maxCoast','LowerLimit','-maxCoast');
forecast=sum2(s,'boundedPrediction','lastClean',delta,'++');
fits=cmp(s,'nearProjection',mag(s,'shortError',sum2(s,'predErr','value',forecast,'+-')),con(s,'shortBand','shortBack'),'<=');
cue=logic(s,'ordinaryCue','OR',{ret,center});
back=logic(s,'recovered','AND',{strobe,wasBad,near,sel(s,'returnCue',fits,lock,cue)});
normal=logic(s,'normal','AND',{resume,cmp(s,'clean','dirty',zero,'=='),...
    logic(s,'physicalOrSmall','OR',{logic(s,'noEvent','NOT',{'event'}),cmp(s,'physical','class',one,'==')})});
permit=logic(s,'permit','OR',{back,normal});
notCaut=logic(s,'notCaution','NOT',{'caution'});
commitOK=logic(s,'commitOK','AND',{permit,notCaut});
enter=logic(s,'startSmall','AND',{'small',cmp(s,'wasClean','dirty',zero,'==')});
state=sel(s,'lockNext',zero,permit,sel(s,'start',one,enter,'shortLatch'));
link(s,sel(s,'keepLock',state,strobe,'shortLatch'),'shortLatch',1);
step=sel(s,'stepAtFault','localTrend',enter,'incrementZ');
link(s,sel(s,'commitStep',step,strobe,'incrementZ'),'incrementZ',1);
init=sum2(s,'project','lastClean',gain(s,'twoStep','localTrend','2'),'++');
advance=sum2(s,'advance','predZ','incrementZ','++');
next=sel(s,'forecast',init,enter,sel(s,'coast',advance,lock,zero));
link(s,sel(s,'holdPred',next,strobe,'predZ'),'predZ',1);
link(s,sel(s,'remember',sel(s,'toDirty',zero,permit,one),'packet','dirty'),'dirty',1);
x=sel(s,'nextClean','value',logic(s,'commit','AND',{strobe,commitOK}),'lastClean');
link(s,x,'lastClean',1);
v=sel(s,'sample',sel(s,'passed',one,commitOK,zero),'packet','lastPass');
pass=sel(s,'lease',v,'live',zero);link(s,pass,'lastPass',1);
% 输出 permit(7口) 仅送 Separate 的 UnitDelay 复位输入，无代数环！
finish(s,{'allowed','prior','current','restored','previousDirty','previousShortLock','permitOut'},...
    {pass,'lastClean',x,back,'dirty','shortLatch',sel(s,'permitNum',one,permit,zero)});
end

function decide86b(s)
% 第86B号事件判别、伸缩累积相位、双层共同失效防护与首包审慎保持。
io(s,{'adjacent','j','sr','k','pr','c','independent','correction','packet','dirty',...
    'U_mHz','boundOK','jointTri','w3Confirmed',...
    'value','live','wNow','cmNow','witNow','budgetPhase',...
    'prevClean','shortLock','permitIn'});
zero=con(s,'zero','0');one=con(s,'one','1');minusOne=con(s,'minus','-1');
absJ=mag(s,'amplitude','j');absC=mag(s,'projection','c');
major=logic(s,'candidate','AND',{'adjacent',cmp(s,'large',absJ,con(s,'threshold','jump'),'>=')});
weak=cmp(s,'blind',mag(s,'slope','k'),con(s,'kHi','thresholdK'),'<');
en=cmp(s,'on_axis',absC,con(s,'min_proj','minCos'),'>=');
can=logic(s,'checked','AND',{en,'independent'});
strong=logic(s,'strong','NOT',{weak});
use=logic(s,'observable','OR',{strong,can});
certified=logic(s,'certified','AND',{use,logic(s,'trust','OR',{strong,cmp(s,'uLive','boundOK',one,'==')})});

mem(s,'lastS','0');mem(s,'priorMotion','0');
raw=div83(s,'viaS3','sr',sel(s,'safeK',one,weak,'k'));
useS=logic(s,'pairStrong','AND',{'adjacent',strong});
z0=sel(s,'currentS',raw,useS,zero);
link(s,sel(s,'keepS',z0,'packet','lastS'),'lastS',1);
imode=con(s,'inertiaMode','useInertia');
rev=cmp(s,'reversal',mul(s,'polarity',z0,'lastS'),zero,'<');
adaptive=logic(s,'returnEdge','AND',{cmp(s,'adaptive',imode,con(s,'two','2'),'=='),...
    cmp(s,'lastWasPhysical','priorMotion',one,'=='),rev});
lead=logic(s,'apply','OR',{cmp(s,'always',imode,one,'=='),adaptive});
cor=gain(s,'lead',sum2(s,'change',z0,'lastS','+-'),'inertia');
zS=sum2(s,'advance',z0,sel(s,'ifLead',cor,lead,zero),'++');
zP=div83(s,'viaPhase',sum2(s,'subtractCommon','pr','correction','++'),sel(s,'safeC','c',en,one));
zp=sel(s,'ifProj',zP,can,zero);
rawZ=sel(s,'rawProof',zp,weak,z0);

% 固定9抽头(K=4,M=8)伸缩累积相位创新子系统
phaseMod=[s '/PhaseCumul'];add_block('built-in/Subsystem',phaseMod,'Position',[400 900 620 1160]);
phaseCumul86b(phaseMod);
% ShortPulse86B 子系统
spMod=[s '/ShortPulse'];add_block('built-in/Subsystem',spMod,'Position',[760 900 980 1200]);
shortPulse86b(spMod);

% 连接 PhaseCumul（使用延迟寄存器输出，无代数环）
% PhaseCumul 输出: phaseReady, ePRef, ePPhys, ePU
pIn={'packet','live','adjacent','value','wNow','cmNow','witNow','c','en','dirty','spMute','uLive','budgetPhase','weak','use','spQuiet','physJump'};
% 注意: spQuiet 和 physJump 仅驱动 PhaseCumul 内的 UnitDelay 下一拍输入，无代数环！
% 先连前15个实时端口，spQuiet/physJump 在 ShortPulse & final code 建立后回接。
pcLinks={'packet','live','adjacent','value','wNow','cmNow','witNow','c',en,'dirty'};
for ii=1:numel(pcLinks),link(s,pcLinks{ii},'PhaseCumul',ii);end
link(s,cmp(s,'uLive2','boundOK',one,'=='),'PhaseCumul',12);
link(s,'budgetPhase','PhaseCumul',13);
link(s,weak,'PhaseCumul',14);link(s,use,'PhaseCumul',15);

% 连接 ShortPulse86B
spArgs={'packet','adjacent','j',rawZ,use,major,'dirty',weak,'independent',...
    'value','prevClean','shortLock','U_mHz',certified,absC,en,...
    'PhaseCumul/1','PhaseCumul/2','PhaseCumul/3','PhaseCumul/4'};
for ii=1:numel(spArgs)
    a=spArgs{ii};
    if contains(a,'/'),line83(s,a,['ShortPulse/' num2str(ii)]);
    else,link(s,a,'ShortPulse',ii);end
end
line83(s,'ShortPulse/6','PhaseCumul/11'); % mute==0 (awake)

for ii=1:5
    nm=['spOut' num2str(ii)];
    if ii==1,ty='boolean';else,ty='double';end
    op(s,nm,'DataTypeConversion',{},'OutDataTypeStr',ty);
    line83(s,['ShortPulse/' num2str(ii)],[nm '/1']);
end
minor='spOut1';
edge=logic(s,'combined','OR',{major,minor});
z=sel(s,'estimate',zp,weak,sel(s,'rawIfShort',z0,minor,zS));
bp=div83(s,'phaseBound',sum2(s,'effective',con(s,'noise','phaseFloor'),gain(s,'double','U_mHz','2'),'++'),...
    sel(s,'safeAbsC',absC,en,one));
bound=sel(s,'bound',bp,weak,con(s,'s3Bound','boxBound'));
margin=sum2(s,'distance',absJ,gain(s,'diameter',bound,'2'),'+-');
check=logic(s,'test','AND',{major,certified});
ok=logic(s,'apart','AND',{check,cmp(s,'positive',margin,zero,'>')});
hitP=cmp(s,'motion',mag(s,'error',sum2(s,'res',z,'j','+-')),bound,'<=');
hitA=cmp(s,'ref',mag(s,'magnitude',z),bound,'<=');
cl=sel(s,'decision',one,hitP,sel(s,'phaseOnly',minusOne,hitA,zero));
rawResult=sel(s,'rawResult','spOut2',minor,sel(s,'normal',cl,ok,zero));

% 双层共同失效防护 (Layer-1 同相抵消守卫 + Layer-2 正交三源污染标志)
absJC=mul(s,'absJC',absJ,absC);
cmFloor=op(s,'cmFloor','MinMax',{con(s,'cCmMin','cancelCmMin'),gain(s,'cCmF',absJC,'cancelCmFrac')},'Function','max','Inputs','2');
wCeil=op(s,'wCeil','MinMax',{con(s,'cWMax','cancelWMax'),gain(s,'cWF',absJC,'cancelWFrac')},'Function','max','Inputs','2');
cancelAmbig=logic(s,'cancelAmbig','AND',{...
    cmp(s,'cmDom',mag(s,'absCmTerm','correction'),cmFloor,'>'),...
    cmp(s,'wSilent',mag(s,'absWRes','pr'),wCeil,'<')});
w3OK=cmp(s,'w3OK','w3Confirmed',one,'==');
jTri=cmp(s,'jTri','jointTri',one,'==');
layer1Hit=logic(s,'layer1Hit','AND',{edge,weak,major,cmp(s,'tentPhys',rawResult,one,'=='),cancelAmbig,logic(s,'noW3','NOT',{w3OK})});
layer2Hit=logic(s,'layer2Hit','AND',{edge,weak,jTri});
jFault=logic(s,'jointFaultLogic','OR',{layer1Hit,layer2Hit});
result=sel(s,'finalCode',zero,jFault,rawResult);

% 解耦首包审慎保持 cautionHold = ~edge & ~dirty & phaseReady & (|ePRef| >= cautionThr)
caut=logic(s,'cautionGate','AND',{logic(s,'noEdge','NOT',{edge}),cmp(s,'cleanNow','dirty',zero,'=='),...
    'PhaseCumul/1',cmp(s,'aboveCaut',mag(s,'absEP','PhaseCumul/2'),con(s,'cautThr','cautionThr'),'>=')});
line83(s,'cautionGate/1','ShortPulse/21');

% 回接 PhaseCumul 的下一拍状态更新控制端口(仅进入 UnitDelay，无代数环！)
% spQuiet = adjacent & ~edge & ~dirty & awake
spQuiet=logic(s,'pcQuiet','AND',{'adjacent',logic(s,'noEdge2','NOT',{edge}),cmp(s,'clean2','dirty',zero,'=='),'ShortPulse/6'});
physJump=logic(s,'pcRebase','AND',{cmp(s,'perm1','permitIn',one,'=='),edge,cmp(s,'code1',result,one,'==')});
link(s,spQuiet,'PhaseCumul',16);link(s,physJump,'PhaseCumul',17);

hit=cmp(s,'positiveClass',result,one,'==');
link(s,sel(s,'keepMotion',sel(s,'motionBit',one,hit,zero),'packet','priorMotion'),'priorMotion',1);
finish(s,{'event','class','weak','proof','separation','minor','residualRef','drift',...
    'jointFault','cautionHold','eP_ref','U_phase'},...
    {edge,result,logic(s,'weakEvent','AND',{edge,weak}),...
     sel(s,'onEvent',z,edge,zero),sel(s,'shortMargin','spOut3',minor,sel(s,'distanceOK',margin,check,zero)),...
     minor,'spOut4','spOut5',jFault,caut,'PhaseCumul/2','PhaseCumul/4'});
end

function phaseCumul86b(s)
% 固定9抽头(K=4, M=8)伸缩累积相位创新，纯标量 UnitDelay，零 Selector/Bus。
io(s,{'packet','live','pair','value','wNow','cmNow','witNow','c','en','dirty',...
    'awake','boundOK','budgetPhase','weak','usable','quietUpdate','rebaseJump'});
z=con(s,'zero','0');one=con(s,'one','1');nine=con(s,'nine','9');
act=cmp(s,'isLive','live',one,'==');
pkt=cmp(s,'isPkt','packet',one,'==');
resetSeq=logic(s,'resetSeq','OR',{logic(s,'noLive','NOT',{act}),logic(s,'noPair','NOT',{'pair'})});
clearAll=logic(s,'clearAll','OR',{resetSeq,'rebaseJump'});

% 计数器 pCnt (0..9)
mem(s,'pCntZ','0');
cntIn=sel(s,'cntStart',z,resetSeq,'pCntZ');
pReady=logic(s,'phaseReadyLogic','AND',{cmp(s,'cntFull',cntIn,nine,'>='),'pair',...
    cmp(s,'notDirty','dirty',z,'=='),'awake'});
cntInc=op(s,'cntCap','Saturate',{sum2(s,'cntPlus',cntIn,one,'++')},'UpperLimit','9','LowerLimit','0');
cntAfter=sel(s,'cntUpdate',z,clearAll,sel(s,'cntAdv',cntInc,'quietUpdate',cntIn));
link(s,sel(s,'cntLive',sel(s,'cntClk',cntAfter,pkt,'pCntZ'),act,z),'pCntZ',1);

% 三路累积相位：ref(f-50), comb(w+2cm), cw(cm-wit)
dRef=sum2(s,'dRef','value',con(s,'nom50','50'),'+-');
dComb=sum2(s,'dComb','wNow',gain(s,'twoCm','cmNow','2'),'++');
dCw=sum2(s,'dCw','cmNow','witNow','+-');

eRef=buildTap9(s,'Ref',dRef,pkt,act,resetSeq,clearAll,'quietUpdate');
eComb=buildTap9(s,'Comb',dComb,pkt,act,resetSeq,clearAll,'quietUpdate');
eCw=buildTap9(s,'Cw',dCw,pkt,act,resetSeq,clearAll,'quietUpdate');

ePRef=sel(s,'outEPRef',eRef,pReady,z);
canP=logic(s,'canPhase','AND',{pReady,logic(s,'notStrong','AND',{'weak','usable'}),...
    'boundOK',cmp(s,'bpOK','budgetPhase',z,'>=')});
ePPhys=sel(s,'outEPPhys',div83(s,'divC',eComb,sel(s,'safeC','c','en',one)),canP,z);
ePU=sel(s,'outEPU',sum2(s,'sumU',mag(s,'absECw',eCw),'budgetPhase','++'),canP,con(s,'neg1','-1'));

finish(s,{'phaseReady','ePRef','ePPhys','ePU'},{pReady,ePRef,ePPhys,ePU});
end

function eOut=buildTap9(s,tag,deltaIn,pkt,act,resetSeq,clearAll,quietUpdate)
z=con(s,['z_' tag],'0');
% 主累加器 P_tag 与 9 级移位寄存器 Z1..Z9
mem(s,['P_' tag],'0');
pPrev=sel(s,['pPre_' tag],z,resetSeq,['P_' tag]);
pNow=sum2(s,['pNow_' tag],pPrev,deltaIn,'++');
pStore=sel(s,['pClr_' tag],z,clearAll,sel(s,['pAdv_' tag],pNow,quietUpdate,pPrev));
link(s,sel(s,['pLiv_' tag],sel(s,['pClk_' tag],pStore,pkt,['P_' tag]),act,z),['P_' tag],1);

zs=cell(1,9);
for k=1:9
    nm=sprintf('Z%d_%s',k,tag);mem(s,nm,'0');
    zs{k}=sel(s,['r' nm],z,resetSeq,nm);
end
% 更新移位链 Z1 <- pNow, Zk <- Z_{k-1}
for k=1:9
    nm=sprintf('Z%d_%s',k,tag);
    if k==1,src=pNow;else,src=zs{k-1};end
    nxt=sel(s,['c' nm],z,clearAll,sel(s,['a' nm],src,quietUpdate,zs{k}));
    link(s,sel(s,['l' nm],sel(s,['k' nm],nxt,pkt,nm),act,z),nm,1);
end
% e = pNow - 0.25*(Z1+Z2+Z3+Z4) - 0.3125*(Z1 - Z9)
s12=sum2(s,['s12_' tag],zs{1},zs{2},'++');
s34=sum2(s,['s34_' tag],zs{3},zs{4},'++');
avg4=gain(s,['avg4_' tag],sum2(s,['s4_' tag],s12,s34,'++'),'0.25');
slp=gain(s,['slp_' tag],sum2(s,['d19_' tag],zs{1},zs{9},'+-'),'0.3125');
eOut=sum2(s,['e_' tag],sum2(s,['e1_' tag],pNow,avg4,'+-'),slp,'+-');
end

function shortPulse86b(s)
% 第86B号短脉冲检测与弱/强区定类（融合原84C四抽头 + 伸缩累积相位 + 返回边沿检测）。
io(s,{'packet','pair','j','qRaw','observable','large','dirty','weak','hasPair',...
    'value','prevClean','shortLock','U_mHz','certified','absC','en',...
    'phaseReady','ePRef','ePPhys','ePU','caution'});
z=con(s,'zero','0');one=con(s,'one','1');six=con(s,'six','6');
for f={'slope','count','mute'},mem(s,f{1},'0');end
x=sum2(s,'innovation','j','slope','+-');q=sum2(s,'sensor','qRaw','slope','+-');
ax=mag(s,'absJ',x);aq=mag(s,'absQ',q);awake=cmp(s,'awake','mute',z,'==');
joint=logic(s,'joint','AND',{'observable',cmp(s,'xMin',ax,con(s,'low','smallAssist'),'>='),...
    cmp(s,'qMin',aq,con(s,'minQ','corrob'),'>='),cmp(s,'same',mul(s,'polarity',x,q),z,'>')});
mem(s,'previousX','0');
smooth=sum2(s,'weighted',x,gain(s,'previousWeight','previousX','.75'),'++');
threshold=cmp(s,'strongRef',mag(s,'smoothed',smooth),con(s,'threshold','smallTrigger'),'>=');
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

% 新增 86B 累积相位触发与短脉冲返回沿触发
byPhase=logic(s,'byPhase','AND',{'phaseReady',cmp(s,'epBig',mag(s,'absEP','ePRef'),con(s,'epT','epThr'),'>='),...
    cmp(s,'epX',ax,con(s,'epXMinC','epXMin'),'>='),cmp(s,'epSame',mul(s,'epProd','ePRef',x),z,'>')});
distClean=mag(s,'distClean',sum2(s,'diffClean','value','prevClean','+-'));
byReturn=logic(s,'byReturn','AND',{cmp(s,'isDirty','dirty',one,'=='),cmp(s,'isSL','shortLock',one,'=='),...
    'pair',cmp(s,'retX',ax,con(s,'retXMin','.042'),'>='),cmp(s,'retNear',distClean,con(s,'retBand','.08'),'<=')});
cross=logic(s,'trigger','OR',{joint,byRef,byPhase,byReturn});

mem(s,'equipped','0');
armed=logic(s,'provisioned','OR',{'hasPair',cmp(s,'seenPair','equipped',one,'==')});
link(s,sel(s,'persist',one,armed,z),'equipped',1);
small=logic(s,'small','AND',{'pair',armed,awake,cmp(s,'warm','count',six,'>='),...
    cmp(s,'on',con(s,'enable','useSmall'),one,'=='),logic(s,'below','NOT',{'large'}),cross});

% 弱区原路径定类 (带动态 4U/|c|)
res=mag(s,'fit',sum2(s,'difference',q,x,'+-'));
dist=sum2(s,'preference',aq,res,'+-');
safeC=sel(s,'safeC','absC','en',one);
reqU=div83(s,'reqU',gain(s,'fourU','U_mHz','4'),safeC);
sepStd=op(s,'sepStd','MinMax',{con(s,'sep','smallMargin'),reqU},'Function','max','Inputs','2');
marginStd=sum2(s,'marginStd',mag(s,'deltaStd',dist),sepStd,'+-');
ok=logic(s,'gate','AND',{small,'certified'});
validStd=logic(s,'acceptStd','AND',{ok,cmp(s,'closerStd',marginStd,z,'>'),...
    cmp(s,'fitsStd',op(s,'bestStd','MinMax',{res,aq},'Function','min','Inputs','2'),con(s,'cap','smallFit'),'<=')});
scoreStd=sel(s,'assignStd',sel(s,'signStd',one,cmp(s,'physStd',dist,z,'>'),con(s,'neg1','-1')),validStd,z);

% 弱区累积相位路径定类 (仅当 phaseReady & ePU>=0 & byPhase & ~byRef)
usePhasePath=logic(s,'usePhasePath','AND',{'phaseReady',cmp(s,'epUOK','ePU',z,'>='),byPhase,logic(s,'noRef','NOT',{byRef})});
dPP=mag(s,'dPP',sum2(s,'diffPP','ePPhys','ePRef','+-'));
dAP=mag(s,'dAP','ePPhys');
distP=sum2(s,'distP',dAP,dPP,'+-');
reqUP=div83(s,'reqUP',gain(s,'fourUP','ePU','4'),safeC);
sepP=op(s,'sepP','MinMax',{con(s,'minSepP','minSepPhase'),reqUP},'Function','max','Inputs','2');
marginP=sum2(s,'marginP',mag(s,'deltaP',distP),sepP,'+-');
validP=logic(s,'acceptP','AND',{ok,cmp(s,'closerP',marginP,z,'>'),...
    cmp(s,'fitsP',op(s,'bestP','MinMax',{dPP,dAP},'Function','min','Inputs','2'),con(s,'capP','phaseFit'),'<=')});
scoreP=sel(s,'assignP',sel(s,'signP',one,cmp(s,'physP',distP,z,'>'),con(s,'neg1P','-1')),validP,z);

weakScore=sel(s,'weakScore',scoreP,usePhasePath,scoreStd);
weakMargin=sel(s,'weakMargin',marginP,usePhasePath,marginStd);

% 强区独立 S3 短脉冲判据
lo=op(s,'minimum','MinMax',{con(s,'noise','0.07'),gain(s,'attenuation',ax,'.25')},'Function','max','Inputs','2');
diffLo=sum2(s,'above',aq,lo,'+-');diffHi=sum2(s,'belowLimit',gain(s,'tail',ax,'2.5'),aq,'+-');
m=op(s,'limits','MinMax',{diffLo,diffHi},'Function','min','Inputs','2');
flr=sum2(s,'quietBand',con(s,'epsilon','.04'),aq,'+-');
quietS=cmp(s,'quietS',flr,z,'>=');
strongProof=logic(s,'confirm','AND',{'same',cmp(s,'inBand',m,z,'>')});
strongCode=sel(s,'strongResult',con(s,'minusOne','-1'),quietS,sel(s,'ifFit',one,strongProof,z));
score=sel(s,'combined',weakScore,'weak',strongCode);
bounded=sel(s,'selectMargin',weakMargin,'weak',sel(s,'sMargin',flr,quietS,m));

learn=logic(s,'learn','AND',{awake,cmp(s,'clean','dirty',z,'=='),logic(s,'noLarge','NOT',{'large'}),logic(s,'noMinor','NOT',{small})});
take=logic(s,'capture','AND',{'pair',learn});
link(s,sel(s,'sampleX',sel(s,'xValue',x,take,z),'packet','previousX'),'previousX',1);
num=op(s,'keepThree','Saturate',{sum2(s,'incRun','goodRun',one,'++')},'UpperLimit','3','LowerLimit','0');
for f={'twoBack','threeBack','goodRun'}
    switch f{1}
        case 'twoBack',src='previousX';
        case 'threeBack',src='twoBack';
        case 'goodRun',src=num;
    end
    val=sel(s,[f{1} 'Value'],src,take,z);
    link(s,sel(s,[f{1} 'Next'],val,'packet',f{1}),f{1},1);
end
learnSlope=logic(s,'learnSlope','AND',{learn,logic(s,'notCaut','NOT',{'caution'})});
inc=sum2(s,'increment','slope',gain(s,'quarter',x,'.25'),'++');
step=op(s,'bounded','Saturate',{inc},'UpperLimit','trendCap','LowerLimit','-trendCap');
rate=sel(s,'rate',step,learnSlope,'slope');
cnt=op(s,'len','Saturate',{sum2(s,'plus','count',one,'++')},'UpperLimit','6','LowerLimit','0');
dec=op(s,'reduce','Saturate',{sum2(s,'minus','mute',one,'+-')},'UpperLimit','2','LowerLimit','0');
left=sel(s,'left',con(s,'two','2'),'large',dec);
stList={'slope','count','mute'};nextList={rate,cnt,left};
for ii=1:3
    st=stList{ii};val=sel(s,[st 'Next'],nextList{ii},'pair',z);
    link(s,sel(s,[st 'Update'],val,'packet',st),st,1);
end
finish(s,{'event','class','marginOut','innovationOut','localDrift','awakeOut'},...
    {small,score,sel(s,'reported',bounded,ok,z),sel(s,'dx',x,'pair',z),sel(s,'drift','slope','pair',z),awake});
end

% 纯标量原生建图辅助函数
function io(s,names)
for j=1:numel(names),add_block('built-in/Inport',[s '/' names{j}],'Port',num2str(j),'Position',[20 55*j 50 55*j+14]);end
end
function finish(s,names,signals)
for j=1:numel(names)
    add_block('built-in/Outport',[s '/' names{j}],'Port',num2str(j),'Position',[1250 60*j 1280 60*j+14]);
    a=signals{j};
    if contains(a,'/'),line83(s,a,[names{j} '/1']);else,link(s,a,names{j},1);end
end
Simulink.BlockDiagram.arrangeSystem(s,'FullLayout','true');set_param(s,'ZoomFactor','FitSystem');
end
function a=op(s,a,type,args,varargin)
i=numel(find_system(s,'SearchDepth',1,'Type','Block'));
x=130+floor(i/10)*115;y=52*mod(i,10)+15;
add_block(['built-in/' type],[s '/' a],'Position',[x y x+46 y+32],varargin{:});
for j=1:numel(args)
    u=args{j};
    if contains(u,'/'),line83(s,u,[a '/' num2str(j)]);else,link(s,u,a,j);end
end
end
function link(s,a,b,j),line83(s,[a '/1'],[b '/' num2str(j)]);end
function line83(s,a,b),add_line(s,a,b,'autorouting','on');end
function a=con(s,n,v),a=op(s,n,'Constant',{},'Value',v,'SampleTime','1');end
function a=sel(s,n,x,c,y),a=op(s,n,'Switch',{x,c,y},'Criteria','u2 ~= 0');end
function a=logic(s,n,kind,u),a=op(s,n,'Logic',u,'Operator',kind,'Inputs',num2str(numel(u)));end
function a=mul(s,n,x,y),a=op(s,n,'Product',{x,y},'Inputs','**');end
function a=div83(s,n,x,y),a=op(s,n,'Product',{x,y},'Inputs','*/');end
function a=sum2(s,n,x,y,kind),a=op(s,n,'Sum',{x,y},'Inputs',kind);end
function a=gain(s,n,x,g),a=op(s,n,'Gain',{x},'Gain',g);end
function a=cmp(s,n,x,y,kind),a=op(s,n,'RelationalOperator',{x,y},'Operator',kind);end
function a=mag(s,n,x),a=op(s,n,'Abs',{x});end
function mem(s,n,v),op(s,n,'UnitDelay',{},'InitialCondition',v,'SampleTime','1');end
