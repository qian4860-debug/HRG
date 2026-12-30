function S=review96(dest,saveSummary)
% 复核逐条证据。缺失、重复或自相矛盾的记录触发错误，性能负结果如实返回。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if nargin<2,saveSummary=false;end
R=@(n)readtable(fullfile(dest,[n '96.csv']),'TextType','string');
J=@(n)jsondecode(fileread(fullfile(dest,[n '96.json'])));
P=J('protocol');F=P.frozen;X=J('supplement');
assert(isequal([F.frameHz F.N F.adc F.dacBits F.dacMode F.track F.pilotVolts],[1700 200 2217 14 2 1 .12]));
assert(isequal([F.good F.epoch F.zero F.scalePct F.scaleRmsStrict F.polePPMStrict F.stopMsMax F.lateValid],[3400 1 2 2 .8 50 280 1700]));
assert(F.angleFull && ~any([F.fls F.rev F.alarm F.clips F.controlCodeDifferences]) && X.arm==1 && ~X.replaceMain);
assert(P.A.slewCperFrame==.0625 && P.A.holdFrames==425 && P.A.Qfrac==16);
S.experiment='WA96';S.scope='Simulation only, X excluded from primary results';
T=R('cases');C=R('control');N=R('native');B=R('bypass');K=R('pairs');D=R('ramps');E=R('events');
A=R('thermal');L=R('edges');V=R('poles');H=R('holdout');
keys(T,{'source'},80);keys(C,{'source'},80);keys(N,{'source'},83);keys(B,{'Q','field'},96);
keys(K,{'stage','unit','g','Q','cal'},20);keys(D,{'Q','slope'},8);keys(E,{'unit','g','event','rule'},32);
keys(A,{'Q','arm','second'},48);keys(L,{'Q','arm','frame'},height(L));keys(V,{'unit','g','omega'},12);keys(H,{'axis','cal'},6);
list=plan96(true);assert(isequal(T.source,["old_30000";"old_24000";list.name]));
assert(isequal(T.stage,["A";"A";list.stage]) && isequal(T.frames,[10200;10200;list.frames]));
assert(isequal([T.unit(3:end) T.g(3:end) T.omega(3:end) T.Q(3:end) T.cal(3:end) T.arm(3:end)],...
 [list.unit list.g 10*list.j list.Q list.cal list.arm]));
assert(isequal(T.source,C.source,N.source(1:80)) && all(T.frames+1==C.frames & C.frames==N.frames(1:80)));
assert(all(T.vetoGood<=T.good & T.vetoRev<=T.rev & T.vetoFls<=T.fls) && all(B.samples==1701));
q=J('strictAll');s=J('strict');assert(q.count==119 && s.count==3 && F.previousSLX==116);
assert(sum([q.models.blocks])==q.blocks && sum([q.models.ports])==q.ports && ...
 isequal(sort({s.models.name}),sort({'WA96_Nav_N200','WA96_Publish','WA96_ThermalSlew'})));
S.structure=struct('count',q.count,'blocks',q.blocks,'ports',q.ports,'new',s.count,...
 'pass',~any([q.forbidden q.matrix_gains q.non_scalar s.forbidden s.matrix_gains s.non_scalar]));
S.checks=struct('primaryTraces',nnz(T.stage~="X"),'supplementaryTraces',nnz(T.stage=="X"),...
 'primaryTicksInclInitial',sum(C.frames(T.stage~="X")),'allTicksInclInitial',sum(C.frames),...
 'bypassMismatches',sum(B.mismatch),'nativeMismatches',sum(N.differences),'thermalDiff',sum(C.thermalDiff),...
 'wordDiff',sum(C.feedbackWordDiff),'directionDiff',sum(C.directionDiff),'peak',max(C.peak),...
 'saturations',sum(C.saturations),'fullChainBitAndOverflowProven',false);
S.checks.pass=~any([B.mismatch;N.differences;C.thermalDiff;C.feedbackWordDiff;C.directionDiff;C.saturations]) && max(C.peak)<2^47;
% Each three-rate pair is formed only from its own public output rows.
base=abs(K.zero)<=F.zero & abs(K.scalePct)<=F.scalePct & K.valid==5100 & K.epoch==1 & K.alarm+K.clips==0;
strict=base & K.good==3400 & K.fls+K.rev==0;
alt=base & K.vetoGood==3400 & K.vetoRev+K.vetoFls==0;
assert(all(K.strict==strict & K.vetoStrict==alt));
for k=1:height(K)
 U=sortrows(T(T.stage==K.stage(k)&T.Q==K.Q(k)&T.unit==K.unit(k)&T.g==K.g(k)&T.cal==K.cal(k),:),'omega');
 assert(isequal(U.omega,[-10;0;10]) && abs(U.rate(2)-K.zero(k))<1e-8 && abs(5*diff(U.rate([1 3]))-100-K.scalePct(k))<1e-8);
 for n={'good','fls','rev','valid','vetoGood','vetoFls','vetoRev','pilot','alarm','clips'}
    assert(sum(U.(n{1}))==K.(n{1})(k));
 end
 assert(max(U.epoch)==K.epoch(k) && max(U.maxPolePPM)==K.maxPolePPM(k));
end
S.primaryPairs=nnz(K.stage~="X");S.strictPairs=nnz(strict & K.stage~="X");S.vetoStrictPairs=nnz(alt & K.stage~="X");
for k=1:2
 Q=30000-6000*(k-1);
 for arm=0:3
    U=T(T.stage=="A" & T.Q==Q & T.arm==arm,:);G=A(A.Q==Q & A.arm==arm,:);Z=L(L.Q==Q & L.arm==arm,:);
    assert(height(U)==1 && isequal(G.second,(1:6)') && height(Z)==U.thermalTransitions);
    assert(G.valid(6)==U.valid && G.fls(6)==U.fls && G.thermal(6)==U.thermal);
    S.A((k-1)*4+arm+1)=struct('Q',Q,'arm',arm,'changes',height(Z),'qThenBand2',nnz(Z.on==0 & Z.badQ & Z.badBand2),...
     'hotValid',G.valid(3),'tailValid',U.valid,'tailFalse',U.fls,'lostAfterFirst',U.gaps,'epoch',U.epoch,...
     'continuousAfterFirst',U.epoch==1 && U.gaps==0 && U.valid==1700,...
     'hotAndTailPass',G.valid(3)==1700 && U.valid==1700 && U.epoch==1 && U.gaps==0 && ...
      G.fls(3)+U.fls+U.clips+sum(G.alarms)==0 && abs(U.rate)<=F.zero);
 end
end
assert(all(H.count==256));S.holdout=table2struct(H(:,{'axis','cal','rms_uV','peak_uV'}));
for cal=1:3
 U=K(K.stage=="B" & K.cal==cal,:);assert(height(U)==4);
 S.B(cal)=struct('cal',cal,'maxAbsZero',max(abs(U.zero)),'scaleRMS',sqrt(mean(U.scalePct.^2)),...
  'zeroPass',nnz(abs(U.zero)<=2),'strict',sum(U.strict),'good',sum(U.good),'fls',sum(U.fls),'rev',sum(U.rev),...
  'vetoGood',sum(U.vetoGood),'vetoFls',sum(U.vetoFls),'vetoRev',sum(U.vetoRev),'unitPass',0);
 for unit=[50 100]
   Y=U(U.unit==unit,:);assert(isequal(sort(Y.g),[1;6]));
   S.B(cal).unitPass=S.B(cal).unitPass+double(all(abs(Y.zero)<=2) && sqrt(mean(Y.scalePct.^2))<.8);
 end
end
for label=["H" "X"]
 U=K(K.stage==label,:);assert(height(U)==2);
 S.(label)=table2struct(U(:,{'Q','zero','scalePct','valid','epoch','fls','good','rev','maxPolePPM','strict'}));
end
U=K(K.stage=="C",:);assert(height(U)==4);
S.C=struct('valid',nnz(U.valid==5100),'polePass',nnz(U.pilot==5100 & U.maxPolePPM<50),...
 'preEdgeUnder50',nnz(U.maxPreEdgePPM<50),'maxPole',max(U.maxPolePPM),'strict',sum(U.strict),...
 'g7LastBadMs',max(V.lastBad_ms(V.g==7)),'g7Censored',sum(V.censored(V.g==7)),...
 'g9False',sum(U.fls(U.g==9)),'g9Good',sum(U.good(U.g==9)));
assert(sum(D.frames)==127500 && all(abs(D.Tend-D.T0-125*sign(D.slope))<1e-5) && all(D.vetoFls<=D.fls));
S.D=struct('valid',sum(D.valid),'frames',sum(D.frames),'afterLock',nnz(D.valid>0 & D.lostAfterLock==0 & D.alarm==0 & D.epochs==1),...
 'entire',nnz(D.valid==D.frames & D.alarm==0),'strict',nnz(D.valid==D.frames & D.epochs==1 & D.alarm+D.clips+D.fls==0),...
 'fls',sum(D.fls),'vetoFls',sum(D.vetoFls),'maxFirst_s',max(D.first_s),'alarms',sum(D.alarm),...
 'observedHot',nnz(D.hot>0),'hotMax',max(D.hotMax,[],'omitnan'));
for r=0:1
 U=E(E.rule==r,:);stop=U.event==2;
 assert(isequal(U.target,repmat([-1;0;-1;1],4,1)) && all(U.valid<=2720));
 S.E(r+1)=struct('rule',r,'firstStopWithin280',nnz(stop & U.first_ms<=280),...
 'stable50StopWithin280',nnz(stop & U.stable50_ms<=280),'settledStopWithin280',nnz(stop & U.settle_ms<=280),...
 'stopCensored',nnz(stop & U.settle_ms>=1600),'latePass',nnz(U.lateValidOK==1700),...
 'lateReversals',nnz((U.event==1|U.event==4) & U.lateValidOK==1700),...
 'wrong',sum(U.wrong),'missing',sum(U.missing),'falseStop',sum(U.falseStop));
end
S.primaryPerformancePass=all([S.A([4 8]).hotAndTailPass]) && S.B(3).unitPass==2 && S.B(3).strict==4 && ...
 all([S.H.strict]) && S.C.polePass==4 && S.C.strict==4 && S.D.strict==8 && ...
 S.E(1).settledStopWithin280==4 && S.E(1).latePass==16;
S.pass=S.primaryPerformancePass && S.structure.pass && S.checks.pass;
if saveSummary
 f=fopen(fullfile(dest,'summary96.json'),'w','n','UTF-8');assert(f>=0);cl=onCleanup(@()fclose(f));
 fprintf(f,'%s\n',jsonencode(S,'PrettyPrint',true));
end
fprintf('WA96 models=%d consistency=%d strict=%d/%d all=%d\n',q.count,S.checks.pass,S.strictPairs,S.primaryPairs,S.pass);
end
function keys(T,cols,n)
assert(height(T)==n && height(unique(T(:,cols)))==n,'Missing or duplicated data');
end
