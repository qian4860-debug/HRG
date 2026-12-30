function S = audit94_evidence95(src, dest)
% 只读第 94 号冻结协议、模型和记录，分开复核单门与逐案结果。
% Independent, read-only audit of the archived WA94 evidence, for WA95.
% audit94_evidence95() reads tests/ and writes only audit94_95* there.
% audit94_evidence95(sourceTests, outputDirectory) keeps the source read-only.
% No review94, run94, model compilation, simulation, refitting or score changes.
if nargin<1 || isempty(src), src=fileparts(mfilename('fullpath')); end
if nargin<2 || isempty(dest), dest=fileparts(mfilename('fullpath')); end
if ~isfolder(dest), mkdir(dest); end
getCSV=@(f)readtable(fullfile(src,[f '.csv']),'TextType','string','VariableNamingRule','preserve');
getJSON=@(f)jsondecode(fileread(fullfile(src,[f '.json'])));
out=@(f)fullfile(dest,['audit94_95' f]);
P=getJSON('protocol94'); assert(strcmp(P.experiment,'WA94'));
A=P.tracks.Track_94A_ADC_DAC_Joint_Floor.gates;
B=P.tracks.Track_94B_MainChain_DualTone_Adaptive.gates;
C=P.tracks.Track_94C_Decoupled_CUSUM_Direction.gates;
U=getJSON('summary94'); old=getJSON('strictAll93'); all94=getJSON('strictAll94'); new=getJSON('strict94');
ov=getCSV('dac94_overload'); bw=getCSV('dac94_bitwidth'); cv=getCSV('conv94_closedloop');
pi94=getCSV('pilot94_standalone'); df=getCSV('diff94_closedloop');
dy=getCSV('direction94_dynamic'); st=getCSV('direction94_stress');
ev=getCSV('events94_200'); h=getCSV('holdout94_86b'); lk=getCSV('linked94_200'); status=getCSV('status94_200');
% Fail closed on missing, duplicated or nonfinite evidence. Do not average partial groups.
checkKeys(ov,{'mode'},3); checkKeys(bw,{'bits','mode'},9);
checkKeys(cv,{'config','g'},22); checkKeys(df,{'unit','g','track','pilotAmp_V'},20);
checkKeys(pi94,{'scenario'},14); checkKeys(dy,{'noise_urad','seed','event'},234);
checkKeys(st,{'kind','level'},7); checkKeys(ev,{'unit','group','dacMode','algorithm','event'},96);
checkKeys(h,{'id'},155); checkKeys(lk,{'unit','id','port'},1216); checkKeys(status,{'unit','id'},16);
assert(isequal(sort(h.id),(1:155)') && height(unique(h(h.id<=144,{'row','arm','rep'})))==144);
assert(all(ismember(cv.g,[1 6])) && numel(unique(cv.config))==11);
assert(all(ismember(ev.algorithm,92:94)) && all(ismember(ev.event,1:4)) && ...
    all(ismember(ev.unit,[50 100])) && all(ismember(ev.group,[11 12])) && all(ismember(ev.dacMode,[0 2])));
assert(all(ismember(lk.unit,[50 100])) && all(ismember(lk.id,1:8)) && all(ismember(lk.port,1:76)));
assert(all(isfinite(lk.maxAbs)) && all(isfinite(ev.settle_ms)) && all(isfinite(ev.opposite)));
assert(all(ismember(lk.discrete,[0 1])) && all(ismember(lk.pass,[0 1])));
assert(isequal(union(string({old.models.name}),string({new.models.name})),sort(string({all94.models.name}))));
assert(height(unique(dy(:,{'noise_urad','seed'})))==26 && numel(unique(dy.event))==9);
trial=unique(dy(:,{'noise_urad','seed','discDiff','maxSlowDiff'})); assert(height(trial)==26);
for T = {cv,df}
    x=T{1}{:,{'zero_urads','scalePct','angleValid','good94','rev94','fls94','clips'}};
    assert(all(isfinite(x),'all') && all(x(:,3:end)>=0,'all'));
end
% Recompute recorded row gates using score92.m / score93.m; keep B2-1 imputation visible.
% In verify94_mainpilot.m the first four g values are ADC labels; case93 is always g1.
proxy=df.track==0 & ismember(df.g,[1 2]);
assert(nnz(proxy)==4 && all(df.unit(proxy)==50) && all(df.beta_deg(proxy)==53.4375));
assert(all(ismember(df.g(~proxy),7:10)) && all(ismember(df.track(~proxy),[0 1])) && ...
    all(ismember(df.unit(~proxy),[50 100])) && all(df.pilotAmp_V(~proxy)==0.12));
cases=[caseRows(cv,true,false(height(cv),1)); caseRows(df,false,proxy)];
rowsA=cases.source=="conv94_closedloop"; rowsB=~rowsA;
g79=rowsB & cases.track==1 & ismember(cases.caseGroup,7:9);
g710=rowsB & cases.track==1 & ismember(cases.caseGroup,7:10);
assert(nnz(g79)==6 && nnz(g710)==8);
cases.meets94B=nan(height(cases),1);
cases.meets94B(g79)=cases.angleValid(g79)/5100>=B.g7_g9_angleValid_ratio_min & ...
    cases.epochMax(g79)<=B.g7_g9_epoch_max & cases.rev94(g79)+cases.fls94(g79)<=B.g7_g9_rev_fls_max;
S.converter22=counts(cases(rowsA,:)); S.pilotAB4=counts(cases(cases.imputed,:));
S.diffMeasured16=counts(cases(rowsB & ~cases.imputed,:)); S.track7to9=counts(cases(g79,:));
S.track7to10=counts(cases(g710,:)); S.track7to9.selectedPass=sum(cases.meets94B(g79));
S.track7to9.goodTotal=sum(cases.good94(g79)); S.track7to9.goodPossible=3400*nnz(g79);
S.track7to10.maxTau_ns=max(df.maxTau_ns(df.track==1));
S.recordedPassConflicts=nnz(cases.recordedPass==1 & cases.strict=="FAIL");
S.recordedPassUnverifiable=nnz(cases.recordedPass==1 & cases.strict=="UNKNOWN");
% Paired event comparisons. Settle is the last incorrect frame, not first hit or 50 ms.
keys={'unit','group','dacMode','event'}; E=sortrows(ev(ev.algorithm==94,:),keys);
for alg=[92 93]
    other=sortrows(ev(ev.algorithm==alg,:),keys); assert(isequal(E(:,keys),other(:,keys)));
    E.(sprintf('settle%d_ms',alg))=other.settle_ms;
    E.(sprintf('opposite%d',alg))=other.opposite;
end
stop=E.event==2; rev=ismember(E.event,[1 4]);
E.stopMaxPass=nan(height(E),1); E.stopMaxPass(stop)=E.settle_ms(stop)<=C.dynamic_8p6s_stop_max_ms_max;
E.lateMissing=1700-E.lateOK; E.deltaOpp93=E.opposite-E.opposite93;
S.events=struct('stopCount',nnz(stop),'stopPass',sum(E.stopMaxPass(stop)), ...
    'meanStop_ms',mean(E.settle_ms(stop)),'maxStop_ms',max(E.settle_ms(stop)), ...
    'meanOpp94',mean(E.opposite(rev)),'meanOpp93',mean(E.opposite93(rev)), ...
    'revCount',nnz(rev),'oppWorse93',nnz(rev & E.deltaOpp93>0), ...
    'oppTied93',nnz(rev & E.deltaOpp93==0),'lateMissingCount',nnz(E.lateMissing>0), ...
    'lateMissingFrames',sum(E.lateMissing),'ev4MaxSettle',max(E.settle_ms(E.event==4)));
% Integrated reference is the common WA94_M2_N200 subchain plus replay94, see link94.
% This is not an independent physical model. Keep per-track tolerances separate.
d=lk.discrete==1; car=lk.port<=30; direction=ismember(lk.key,["motion","motionValid","slow"]);
assert(nnz(direction)==16*3 && all(lk.port(direction)>=65 & lk.port(direction)<=67));
assert(all(lk.frames==3741+10880*(lk.g==11)));
S.link=struct('cases',height(status),'portRows',height(lk),'samplesPerPort',sum(lk.frames(lk.port==1)), ...
    'discreteDiff',sum(lk.diff(d)),'maxCont',max(lk.maxAbs(~d)), ...
    'maxCarrierCommon',max(lk.maxAbs(car & ~d)), ...
    'maxDirectionCont',max(lk.maxAbs(direction & ~d)), ...
    'dirPortsOver',nnz(direction & ~d & lk.maxAbs>C.native_max_abs_err), ...
    'allContPortsOverC',nnz(~d & lk.maxAbs>C.native_max_abs_err), ...
    'standaloneDirectionCont',max(trial.maxSlowDiff),'standaloneDirDiff',sum(trial.discDiff), ...
    'reportedPassDisagree',nnz(lk.pass~=((d & lk.diff==0) | (~d & lk.maxAbs<1e-7))));
L=lk((~d & lk.maxAbs>C.native_max_abs_err) | (d & lk.diff~=0),:);
L.directionOutput=ismember(L.key,["motion","motionValid","slow"]);
L.exceedsB=~logical(L.discrete) & L.maxAbs>B.native_max_abs_err;
% Do not interpret every nonzero direction as a false alarm on a mixed-motion trace.
nom=h.id<=144;
S.holdout=struct('wrong',sum(h.wrong86b(nom)),'badUse',sum(h.badUse86b(nom)), ...
    'nominalNonzero93',sum(h.dir93False(nom)),'nominalNonzero94',sum(h.dir94False(nom)), ...
    'stressWrong',sum(h.wrong86b(~nom)),'stressBadUse',sum(h.badUse86b(~nom)));
S.holdout.truthMatchedFalseAlarms="not derivable from aggregate nnz";
S.holdout.guardScope="wrong86b at front/back, badUse86b on fault fronts, not all samples";
% Compare retained per-model statistics only. Matching counts do not certify binary hashes.
[tf,loc]=ismember(string({old.models.name}),string({all94.models.name}));
assert(all(tf)); prev=all94.models(loc);
S.inventory=struct('count',all94.count,'blocks',all94.blocks,'ports',all94.ports, ...
    'oldStatsMatching',nnz(arrayfun(@(x,y)isequal(x,y),old.models(:),prev(:))), ...
    'oldByteIdentity',"not established by model statistics", ...
    'forbidden',all94.forbidden,'matrix',all94.matrix_gains,'nonScalar',all94.non_scalar);
m=new.models; roots=ismember(string({m.name}),["WA94_Nav_N200","WA94_M2_N200"]);
S.inventory.zeroWitness=(nnz(roots)==2 && all([m(roots).inputs]==0));
S.inventory.countsConsistent=(all94.count==105 && old.count==100 && new.count==5 && ...
    all94.blocks==sum([all94.models.blocks]) && all94.ports==sum([all94.models.ports]) && ...
    all94.forbidden+all94.matrix_gains+all94.non_scalar+new.forbidden+new.matrix_gains+new.non_scalar==0);
S.inventory.zThr=P.frozen_invariants.zThr_frozen_mrad_s;
srcDir=fullfile(src,'..','readout');
zt=regexp(fileread(fullfile(srcDir,'direction94.m')),'(?m)^zThr\s*=\s*([\d.]+)','tokens','once');
zg=regexp(fileread(fullfile(srcDir,'direction94_graph.m')),'(?m)^g.constant\(''ZThr'',\s*([\d.]+)','tokens','once');
S.inventory.zThrSourcesMatch=(str2double(zt{1})==S.inventory.zThr && str2double(zg{1})==S.inventory.zThr);
% Read the original five XML archives without running any model callbacks.
X=xml94(src,m,P);
S.inventory.xmlBlocks=sum(X.blocks); S.inventory.xmlLinkedBlocks=sum(X.libraryLinks);
S.inventory.xmlForbidden=sum(X.forbidden); S.inventory.xmlExplicitNonElementwise=sum(X.nonElementwise);
S.inventory.xmlTopIO=all(X.topIOMatch); S.inventory.xmlFrozenParameters=all(X.frozenMatch);
S.inventory.xmlScope="Five WA94 archives before library expansion. No compiled port-width inference.";
% Frozen gates in protocol order. The "asReviewed" values replicate scope only;
% a gate may be internally passed on a narrower data set than the protocol names.
G=table('Size',[0 8],'VariableTypes',{'string','string','string','double','double','logical','double','logical'}, ...
    'VariableNames',{'track','key','measure','limit','observed','pass','asReviewed','passAsReviewed'});
of=bw.oddFund_uV(bw.bits==14); assert(numel(of)==3);
gain=bw.oddFund_uV(bw.bits==14 & bw.mode==1)/bw.oddFund_uV(bw.bits==14 & bw.mode==2);
k1=cv.config=="mypipe2217_16bCIC_AD9707_DEF2AW"; k2=cv.config=="mypipe2255_14bCIC_AD9707_DEF2AW";
assert(nnz(k1)==2 && nnz(k2)==2);
S.rmsScalePct=[sqrt(mean(cv.scalePct(k1).^2)),sqrt(mean(cv.scalePct(k2).^2))];
S.odd14Gain=gain; S.converterSelected=counts(cases(find(k1|k2),:)); %#ok<FNDSB>
dacStandalone=max([ov.nativeMaxVoltErr;ov.nativeMaxCarryErr;bw.nativeMaxVoltErr;bw.nativeMaxCarryErr]);
assert(all([ov.nativeCodeDiff;bw.nativeCodeDiff]==0));
gate("A","overload_reopen_max_lsb","max abs LSB, 3 modes",max(abs(ov.reopenCode_LSB)));
gate("A","def2_vs_ef1_14b_improvement_min_x","EF1/DEF2 odd fundamental",gain);
gate("A","matched_psd_and_mypipe_cic_scale_rms_pct_max","max pair RMS, 2217/2255 + AD9707 equivalent",max(S.rmsScalePct));
gate("A","native_max_abs_err","DAC standalone, carrier shared-path ports 1..30", ...
    max(dacStandalone,S.link.maxCarrierCommon),max([ov.nativeMaxVoltErr;bw.nativeMaxVoltErr]));
p5=pi94.scenario=="pole_5pct";
steps=ismember(pi94.scenario,["step_600ppm_10urad","step_600ppm_35urad"]);
assert(nnz(p5)==1 && nnz(steps)==2 && all(isfinite(pi94.t90_ms(steps))));
gate("B","nonlinear_5pct_pole_err_mrad_max","absolute endpoint only",abs(pi94.diffErrEnd_mrad(p5)));
gate("B","nonlinear_5pct_false_delay_ns_max","absolute endpoint only",abs(pi94.tauErrEnd_ns(p5)));
gate("B","step_t90_ms_max","worst first crossing at 10/35 urad",max(pi94.t90_ms(steps)));
gate("B","g7_g9_angleValid_ratio_min","minimum over 6 tracked cases",min(cases.angleValid(g79))/5100);
gate("B","g7_g9_epoch_max","maximum over 6 tracked cases",max(cases.epochMax(g79)));
gate("B","g7_g9_rev_fls_max","maximum sum over 6 tracked cases",max(cases.rev94(g79)+cases.fls94(g79)));
gate("B","native_discrete_diff","pilot standalone and all integrated ports",sum(pi94.nativeDiscDiff)+S.link.discreteDiff);
gate("B","native_max_abs_err","pilot standalone and all integrated ports",max(max(pi94.nativeMaxContErr),S.link.maxCont));
r75=st.kind=="static" & st.level==7.5; r12=st.kind=="glitch" & st.level==12;
assert(nnz(r75)==1 && st.trials(r75)==50 && st.totalFrames(r75)==850000);
assert(nnz(r12)==1 && st.trials(r12)==30 && st.totalFrames(r12)==306000);
gate("C","static_7p5urad_50x10s_false_frames_max","nonzero frames",st.dir94(r75));
gate("C","glitch_12urads_200ms_better_than_dir92","aggregate count strictly smaller",st.dir94(r12)<st.dir92(r12));
gate("C","dynamic_8p6s_stop_max_ms_max","maximum of 8 stops (review used mean)",S.events.maxStop_ms,S.events.meanStop_ms);
gate("C","dynamic_8p6s_rev_opp_mean_better_than_dir93","16 paired reversals, events 1 and 4",S.events.meanOpp94<S.events.meanOpp93);
gate("C","holdout86b_144_wrong_max","144 nominal traces only",S.holdout.wrong);
gate("C","holdout86b_144_baduse_max","144 nominal traces only",S.holdout.badUse);
gate("C","native_discrete_diff","standalone and linked motion/valid",sum(trial.discDiff)+sum(lk.diff(direction & d)),sum(trial.discDiff));
gate("C","native_max_abs_err","standalone and linked direction slow (port 67)", ...
    max(S.link.maxDirectionCont,max(trial.maxSlowDiff)),max(trial.maxSlowDiff));
assert(height(G)==numel(fieldnames(A))+numel(fieldnames(B))+numel(fieldnames(C)));
assert(height(unique(G(:,{'track','key'})))==height(G));
S.gates=struct('total',height(G),'strictPass',nnz(G.pass),'asReviewedPass',nnz(G.passAsReviewed), ...
    'allPassed',all(G.pass),'strictFailed',G.track(~G.pass)+"."+G.key(~G.pass));
S.gates.standaloneCStrictPass=nnz(G.pass)+double(~G.pass(end) && G.passAsReviewed(end));
S.gates.note="C native uses WA94_Direction plus direction outputs of WA94_Nav_N200. Standalone-only results reported separately.";
S.static7p5=st.dir94(r75); S.glitch12=[st.dir92(r12),st.dir93(r12),st.dir94(r12)];
S.glitch80=st{st.kind=="glitch" & st.level==80,{'dir92','dir93','dir94'}};
S.syntheticTrials=height(trial);
base24=dy.seed>=93001 & dy.seed<=93024 & ismember(dy.event,["startPos","reverseNeg","stop","startNeg","reversePos"]);
S.late24=sum(dy.lateOK94(base24)); S.late24Possible=1700*nnz(base24);
S.aaf=table2struct(pi94(pi94.aaf_kHz>0,{'aaf_kHz','diffErrEnd_mrad','validFrames','alarmFrames'}));
% Reconcile all numeric summary fields rather than treating summary flags as the source of truth.
recalc=struct('overloadReopenMax_LSB',max(abs(ov.reopenCode_LSB)),'dac14_def2_vs_ef1_x',gain,...
 'mypipe2217_scaleRMS_pct',S.rmsScalePct(1),'mypipe2255_scaleRMS_pct',S.rmsScalePct(2), ...
 'pole5pct_err_mrad',pi94.diffErrEnd_mrad(p5),'step_t90_10urad_ms',pi94.t90_ms(pi94.scenario=="step_600ppm_10urad"), ...
 'g7_g9_minValid',min(cases.angleValid(g79)),'g7_g9_maxEpoch',max(cases.epochMax(g79)), ...
 'g7_g9_passCount',S.track7to9.pass,'g7_g9_total',nnz(g79),'static7p5_false94',S.static7p5, ...
 'glitch12_dir94',st.dir94(r12),'glitch12_dir92',st.dir92(r12), ...
 'realStopMean94_ms',S.events.meanStop_ms,'realStopMax94_ms',S.events.maxStop_ms, ...
 'realStopMax93_ms',max(E.settle93_ms(stop)),'realStopMax92_ms',max(E.settle92_ms(stop)), ...
 'realStopMaxStretch280Pass',all(E.stopMaxPass(stop)), ...
 'realRevOpp94',S.events.meanOpp94,'realRevOpp93',S.events.meanOpp93, ...
 'holdout86b_wrong',S.holdout.wrong,'holdout86b_badUse',S.holdout.badUse, ...
 'holdout86b_dir94_false',S.holdout.nominalNonzero94,'holdout86b_dir93_false',S.holdout.nominalNonzero93, ...
 'linkedPorts',height(lk),'linkedMaxCont',S.link.maxCont,'strictTotalSLX',all94.count, ...
 'strictTotalBlocks',all94.blocks,'strictTotalPorts',all94.ports);
fields=fieldnames(U); assert(isempty(setxor(fields,fieldnames(recalc))));
mismatch=cellfun(@(f)~isequaln(double(U.(f)),double(recalc.(f))) && ...
    abs(U.(f)-double(recalc.(f)))>1e-12*max(1,abs(U.(f))),fields);
S.summaryComparison=struct('fields',numel(fields),'mismatches',sum(mismatch));
S.summaryComparison.names=string(fields(mismatch));
S.scope="Archived aggregates, no resimulation. No inference of per-frame direction truth or chip behavior.";
writetable(X,out('_xml.csv'));
writetable(G,out('_gates.csv')); writetable(cases,out('_cases.csv'));
writetable(E,out('_events.csv')); writetable(L,out('_linked_over_1em9.csv'));
fid=fopen(out('_summary.json'),'w','n','UTF-8'); assert(fid>=0);
cleanup=onCleanup(@()fclose(fid)); fprintf(fid,'%s\n',jsonencode(S,'PrettyPrint',true)); clear cleanup
fprintf('Archived WA94: %d/%d strict frozen gates; g7-g9 %d/%d strict cases; %d/%d stops <= %.0f ms.\n',...
    S.gates.strictPass,S.gates.total,S.track7to9.pass,S.track7to9.total,S.events.stopPass,S.events.stopCount,C.dynamic_8p6s_stop_max_ms_max);

    function gate(track,key,measure,obs,asReviewed)
        if nargin<5, asReviewed=obs; end
        switch track
            case "A", limit=A.(key);
            case "B", limit=B.(key);
            case "C", limit=C.(key);
        end
        assert(isscalar(obs) && isfinite(obs) && isfinite(asReviewed));
        if islogical(limit)
            test=@(x) x==double(limit);
        elseif contains(key,"_min")
            test=@(x) x>=limit;
        else
            test=@(x) x<=limit;
        end
        G(end+1,:)={track,key,measure,double(limit),double(obs),test(obs),double(asReviewed),test(asReviewed)};
    end
end

function checkKeys(T,keys,n)
assert(height(T)==n && height(unique(T(:,keys)))==n,'Incomplete or duplicated evidence');
end

function R=caseRows(T,isConv,imputed)
n=height(T); sourceRow=(1:n)'; caseGroup=T.g;
if isConv
    source=repmat("conv94_closedloop",n,1); profile=T.config;
    unit=50*ones(n,1); track=zeros(n,1); pilotAmp_V=0.12*ones(n,1);
    epochMax=nan(n,1); recordedPass=T.pass;
else
    source=repmat("diff94_closedloop",n,1); profile=repmat("mypipe2217_16bCIC_16bDEF2AW",n,1);
    profile(imputed & T.g==1)="Ref94_16bSAR_16bDEF2AW"; caseGroup(imputed)=1;
    unit=T.unit; track=T.track; pilotAmp_V=T.pilotAmp_V; epochMax=T.epochMax; recordedPass=T.pass94;
end
R=table(source,sourceRow,profile,unit,caseGroup,track,pilotAmp_V,recordedPass,imputed);
R=[R T(:,{'g','beta_deg','zero_urads','scalePct','angleValid','good94','rev94','fls94','clips'})];
R.epochMax=epochMax;
% Discard imputed fields in this derivative. Preserve all raw source CSVs.
cols={'angleValid','good94','rev94','fls94','clips','epochMax'};
R{imputed,cols}=nan(nnz(imputed),numel(cols)); R.goodMissing=3400-R.good94;
checks=[abs(R.zero_urads)<=2,abs(R.scalePct)<=2,R.angleValid==5100,R.good94==3400,...
        R.rev94==0,R.fls94==0,R.clips==0];
labels=["zero","scale","valid","good","rev","fls","clips"];
checks(imputed,3:end)=true; % excluded below; never certify imputed rows
R.reason=strings(n,1); R.strict=repmat("PASS",n,1); R.strict(imputed)="UNKNOWN";
for k=1:n
    if any(~checks(k,:))
        R.strict(k)="FAIL"; R.reason(k)=join(labels(~checks(k,:)),"+");
    end
    if imputed(k), R.reason(k)=strip(R.reason(k)+" missing_non_rate_metrics"); end
end
R.strictWithEpoch=R.strict;
if isConv, R.strictWithEpoch(:)="NOT_RECORDED";
else, R.strictWithEpoch(~imputed & epochMax>1)="FAIL"; end
end

function c=counts(T)
c=struct('total',height(T),'fullyMeasured',nnz(~T.imputed),'decidable',nnz(T.strict~="UNKNOWN"),...
    'pass',nnz(T.strict=="PASS"),'fail',nnz(T.strict=="FAIL"),'unknown',nnz(T.strict=="UNKNOWN"));
end

function X=xml94(src,m,P)
% Static inspection only. Do not extract files, load models or execute callbacks.
bad=["MATLABFcn","InterpretedMATLABFcn","MATLABSystem","S-Function","M-S-Function", ...
    "FromWorkspace","Mux","Demux","Selector","Concatenate","DiscreteFir","VectorConcatenate",...
    "MatrixConcatenate","Reshape","LookupNDDirect","Goto","From","ModelReference"];
n=numel(m); X=table('Size',[n 9], ...
    'VariableTypes',{'string','double','double','double','double','double','double','logical','logical'}, ...
    'VariableNames',{'name','blocks','libraryLinks','forbidden','nonElementwise','inputs','outputs','topIOMatch','frozenMatch'});
for k=1:n
    name=string(m(k).name); file=fullfile(src,'..','final',name+".slx");
    [xml,top]=readSystems(file);
    blockTokens=regexp(xml,'<Block BlockType="([^"]+)"','tokens');
    kinds=string([blockTokens{:}]); links=nnz(kinds=="Reference");
    forbidden=nnz(ismember(kinds,bad) | startsWith(kinds,"Bus") | endsWith(kinds,"ToBus")) ...
        +numel(regexp(xml,'<P Name="SFBlockType">MATLAB Function</P>','start'));
    gains=regexp(xml,'(?s)<Block BlockType="Gain"[^>]*>.*?</Block>','match');
    nonElementwise=nnz(contains(gains,'Name="Multiplication"') & ~contains(gains,'>Element-wise(K.*u)</P>'));
    inputs=numel(strfind(top,'<Block BlockType="Inport"'));
    outputs=numel(strfind(top,'<Block BlockType="Outport"'));
    io=inputs==m(k).inputs && outputs==m(k).outputs;
    frozen=true; p=P.frozen_invariants;
    if ismember(name,["WA94_Nav_N200","WA94_M2_N200"])
        w=2*pi/p.N_base;
        frozen=xmlHas(xml,'Carrier',p.carrier_Hz,1) && xmlHas(xml,'Kstart',505,1) && ...
            xmlHas(xml,'Kend',705,1) && xmlHas(xml,'WinPh',w,1) && ...
            xmlHas(xml,'Ph1',5*w,2) && xmlHas(xml,'Ph2',9*w,2) && p.carrier_Hz/4==p.frame_Hz;
    end
    if ismember(name,["WA94_Direction","WA94_Nav_N200"])
        frozen=frozen && xmlHas(xml,'ZThr',p.zThr_frozen_mrad_s,1);
    end
    X(k,:)={name,numel(kinds),links,forbidden,nonElementwise,inputs,outputs,io,frozen};
end
end

function ok=xmlHas(xml,name,value,cnt)
pattern=['(?s)<Block BlockType="(?:Constant|Gain)" Name="' name '"[^>]*>(?:(?!</Block>).)*?' ...
    '<P Name="(?:Gain|Value)">([^<]+)</P>'];
vals=regexp(xml,pattern,'tokens');
ok=numel(vals)==cnt && all(abs(str2double([vals{:}])-value)<=2*eps(value));
end

function [xml,root]=readSystems(file)
z=java.util.zip.ZipFile(char(file)); closeZ=onCleanup(@()z.close()); %#ok<NASGU>
entries=z.entries(); docs={}; root='';
while entries.hasMoreElements()
    entry=entries.nextElement(); entryName=char(entry.getName());
    if ~startsWith(entryName,'simulink/systems/') || ~endsWith(entryName,'.xml'), continue; end
    scanner=java.util.Scanner(z.getInputStream(entry),'UTF-8');
    closeS=onCleanup(@()scanner.close());
    scanner.useDelimiter('\A'); txt=char(scanner.next()); clear closeS
    docs{end+1}=txt; %#ok<AGROW>
    if strcmp(entryName,'simulink/systems/system_root.xml'), root=txt; end
end
assert(~isempty(root)); xml=strjoin(docs,newline);
end
