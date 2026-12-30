function S=review95(dest,saveSummary)
% 只读验收记录，分别判定基线、补充对照和未覆盖的门限。
% #95 evidence-only review. No threshold retuning and no model execution.
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if nargin<2,saveSummary=false;end
R=@(n)readtable(fullfile(dest,[n '.csv']),'TextType','string');
J=@(n)jsondecode(fileread(fullfile(dest,[n '.json'])));
P=J('protocol95');C=P.common;G=C.strict;
assert(C.N==200 && C.fs==1360000 && C.frameHz==1700 && P.A.maxDeltaZero==.15 && ...
 P.A.maxDeltaScalePct==.15 && P.B.g1g6.rmsScalePctStrictLess==.8 && ...
 P.B.g7g9.polePPMStrictLess==50 && P.B.dynamic.stop_max_ms==280 && G.good==3400 && ...
 G.angleValid==5100 && G.absZero==2 && G.absScalePct==2);
S.experiment='WA95';S.scope='Civilian sensor simulation, no silicon, board or RTL qualification';
E=R('audit94_95_gates');assert(height(E)==20);
standalone=E.pass;mask=E.track=="C" & E.key=="native_max_abs_err";
assert(nnz(mask)==1);standalone(mask)=E.passAsReviewed(mask);
S.prior=struct('gatesIncludingLinked',sum(E.pass),'gatesStandalone',sum(standalone),'originalReview',sum(E.passAsReviewed));
T=R('fixed95_closedloop');L=R('fixed95_control_checks');Y=R('fixed95_g11');
keys(T,{'unit','g'},8);keys(L,{'unit','g','omega'},26);keys(Y,{'unit','segment'},8);
U=R('fixed95_runs');keys(U,{'unit','g','j'},24);
dz=T.zero95-T.zero94;ds=T.scale95-T.scale94;
for k=1:height(T)
    part=sortrows(U(U.g==T.g(k)&U.unit==T.unit(k),:),'j');assert(isequal(part.j,[-1;0;1]));
    assert(abs(part.rate(2)-T.zero95(k))<1e-8 && abs(5*(part.rate(3)-part.rate(1))-100-T.scale95(k))<1e-8);
    assert(sum(part.good)==T.good(k)&&sum(part.valid)==T.angleValid(k)&&sum(part.fls+part.rev)==T.fls(k)+T.rev(k));
end
i=T.g>=7;assert(nnz(i)==6);
a.staticPass=nnz(abs(dz)<=P.A.maxDeltaZero & abs(ds)<=P.A.maxDeltaScalePct);
a.staticCases=height(T);a.maxDeltaZero=max(abs(dz));a.maxDeltaScalePct=max(abs(ds));
a.validityPass=nnz(T.angleValid(i)==5100 & T.epochMax(i)==1 & T.rev(i)+T.fls(i)==0);
a.strictPass=nnz(abs(T.zero95)<=2 & abs(T.scale95)<=2 & T.good==3400 & T.angleValid==5100 & T.epochMax==1 & ...
 T.rev+T.fls+T.clips==0);
for k=1:2
    q=sortrows(Y(Y.unit==50*k,:),'segment');assert(isequal(q.target,[-1;0;-1;1]));
    a.g11(k).unit=k*50;
    a.g11(k).deltaZero=q.rate95(2)-q.rate94(2);
    a.g11(k).deltaScalePct=5*((q.rate95(4)-q.rate95(3))-(q.rate94(4)-q.rate94(3)));
    a.g11(k).pass=abs(a.g11(k).deltaZero)<=.15 && abs(a.g11(k).deltaScalePct)<=.15;
end
a.linkedFramesWithInitial=sum(L.frames);a.ctrlWordDiff=sum(L.feedbackMismatch);a.directionDifferences=sum(T.dirCodeDiff);
a.ctrlSaturations=sum(L.ctrlSat);a.maxTimingError=max(L.maxTimingError);
d=R('fixed95_direction_cases');w=R('fixed95_dac_cases');q=R('fixed95_pilot_cases');h=R('fixed95_readout_cases');ctrl=J('control95');
assert(height(d)==26 && height(w)==9 && height(q)==14 && height(h)==1 && all(L.ports==76));
a.moduleCases=[sum(d.ticks) sum(w.ticks) sum(q.frames) sum(h.ticks) ctrl.frames];
a.moduleDifferences=[sum(d.codeDifferences) sum(w.codeDifferences) sum(q.codeDifferences) sum(h.codeDifferences) ctrl.mismatch];
a.peakCheckedInteger=max([w.peakInt48;q.peakInt48;h.peakInt48;ctrl.peak;L.peakInt]);
a.moduleSaturations=sum(q.saturation24)+sum(h.saturation24)+ctrl.satCount;
a.fullChainBitAndOverflowProven=false;
a.pass=a.staticPass==8 && all([a.g11.pass]) && a.validityPass==6 && ~any(a.moduleDifferences) && a.fullChainBitAndOverflowProven;
S.A=a;
S.B=budget(R('pipe95_pairs'),R('pipe95_traces'),R('pipe95_events'),P);
S.supplementaryOnly=budget(R('trim95_pairs'),R('trim95_traces'),R('trim95_events'),P);
ci=J('cic95_check');assert(ci.passed);S.cicVerified=ci.passed;
S.C=J('aaf95_review');
S.C.pass=S.C.nominal200_mrad<P.C.at200NominalAbsMradStrictLess && S.C.mode1BudgetComplete && S.C.budgetGroups==9;
for n={'pipe95_ramps','thermal95_nav'}
    r=R(n{1});keys(r,{'Q','slope'},8);assert(sum(r.frames)==127500);
    assert(all(abs(r.Tend-r.T0-125*sign(r.slope))<1e-5));
    H=struct('frames',sum(r.frames),'valid',sum(r.angleValid),'alarm',sum(r.alarm),...
     'strict',nnz(r.angleValid==r.frames & r.alarm==0),...
     'afterLock',nnz(r.angleValid>0 & r.lostAfterLock==0 & r.alarmLocked==0),...
     'maxAcquisition_s',max(r.first_s),'gapsAfterLock',sum(r.lostAfterLock),...
     'falsePublished',sum(r.fls),'hotObservedCases',nnz(r.hotFrames>0),'maxHotPPM',max(r.hotMaxPPM,[],'omitnan'));
    S.D.(n{1})=H;
end
hot=R('thermal95_hot');keys(hot,{'Q'},2);assert(all(hot.frames==1700 & hot.tempC==85));
S.D.endpointDiagnostic=table2struct(hot);
m=J('strictAll95');v=J('vectors95');assert(m.count==numel(m.models) && numel(fieldnames(v.vectors))==5);
S.D.models=m.count;S.D.blocks=m.blocks;S.D.ports=m.ports;S.D.structuralPass=m.count>=C.strict_min_models && ...
 m.forbidden==0 && m.matrix_gains==0 && m.non_scalar==0;
S.D.vectorFilesPass=v.codeDifferences==0;
S.D.pass=S.D.thermal95_nav.strict==8 && S.D.structuralPass && S.D.vectorFilesPass;
S.pass=S.A.pass && S.B.pass && S.C.pass && S.D.pass;
if saveSummary
    fid=fopen(fullfile(dest,'summary95.json'),'w','n','UTF-8');assert(fid>=0);cl=onCleanup(@()fclose(fid));
    fprintf(fid,'%s\n',jsonencode(S,'PrettyPrint',true));
end
fprintf('WA95 A=%d B=%d C=%d D=%d all=%d\n',S.A.pass,S.B.pass,S.C.pass,S.D.pass,S.pass);
end
function keys(t,k,n)
assert(height(t)==n && height(unique(t(:,k)))==n,'Incomplete or duplicated records');
end
function b=budget(T,X,E,P)
keys(T,{'chip','unit','g'},20);keys(X,{'chip','unit','g','omega'},60);
keys(E,{'unit','group','dacMode','event'},32);
for k=1:height(T)
    q=sortrows(X(T.g(k)==X.g & X.unit==T.unit(k) & X.chip==T.chip(k),:),'omega');
    assert(isequal(q.omega,[-10;0;10]) && abs(q.rate(2)-T.zero(k))<1e-7 && ...
        abs(5*(q.rate(3)-q.rate(1))-100-T.scalePct(k))<1e-7);
    assert(sum(q.angleValid)==T.angleValid(k) && sum(q.good)==T.good(k) && sum(q.rev+q.fls)==T.rev(k)+T.fls(k) && ...
        max(q.epoch)==T.epoch(k) && sum(q.clips)==T.clips(k) && max(q.maxPolePPM)==T.maxPolePPM(k));
end
strict=abs(T.zero)<=2 & abs(T.scalePct)<=2 & T.angleValid==5100 & T.epoch==1 & T.good==3400 & T.rev+T.fls+T.clips==0;
assert(all(strict==T.strict));b.strictPairs=nnz(strict);b.validPairs=nnz(T.angleValid==5100);
i=T.g>=7;assert(nnz(i)==12);a=P.B.g7g9;
b.polePass=nnz(T.maxPolePPM(i)<a.polePPMStrictLess & T.pilotValid(i)==5100);
b.anglePass=nnz(T.angleValid(i)==a.angleValid);b.maxPolePPM=max(T.maxPolePPM(i));b.blindPass=0;
for chip=[2217 2255]
 for unit=[50 100]
    z=T(T.chip==chip & T.unit==unit & T.g<=6,:);assert(height(z)==2);
    b.blindPass=b.blindPass+double(max(abs(z.zero))<=P.B.g1g6.absZero && ...
        sqrt(mean(z.scalePct.^2))<P.B.g1g6.rmsScalePctStrictLess);
 end
end
b.latePass=nnz(E.lateValidOK==1700);b.ev4Pass=nnz(E.event==4 & E.lateValidOK==1700);
b.stopMaxMs=max(E.settle_ms(E.event==2));b.stopWithin280=nnz(E.event==2 & E.settle_ms<=280);
b.pass=b.blindPass==4 && b.anglePass==12 && b.polePass==12 && b.latePass==32 && b.stopWithin280==8;
end
