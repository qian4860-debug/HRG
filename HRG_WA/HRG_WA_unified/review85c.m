function result=review85c(folder)
% 快速复核归档证据。把缺发、越界、漏检、共同故障和短窗标度反例一同列为回归条件。
if nargin<1,folder=fullfile(fileparts(mfilename('fullpath')),'tests');end
get=@(n)jsondecode(fileread(fullfile(folder,[n '.json'])));
tab=@(n)readtable(fullfile(folder,[n '.csv']));
if isfile(fullfile(folder,'strictAll86full.json')),a=get('strictAll86full');else,a=get('strict85c');end
assert(a.count>=8 && a.forbidden+a.matrix_gains+a.non_scalar==0);
models={a.models.name};
assert(nnz(startsWith(models,'WA85C_Nav_'))==3 && nnz(startsWith(models,'WA86_Thermal_'))==3);
assert(all(ismember({'WA_Guard_Nav86U','WA86_AllPass'},models)));
f=get('fit85c');P=tab('pairs85c');T=tab('cases85c');V=tab('transfer85c');
assert(height(P)==42 && height(T)==138 && height(unique(T(:,{'mode','id'})))==138);
for j=1:3
    test=P.mode==j & P.training==0;
    assert(f(j).designRank==1+nnz(f(j).coeff) && f(j).designCondition<30);
    assert(nnz(test)==6 && isempty(intersect([f(j).zero(:);f(j).pairs(:)],[P.minus(test);P.plus(test)])));
end
assert(sum(T.wrong)==0 && sum(T.ungatedFalse)>0 && sum(T.("false"))==0);
assert(all(T.published(T.id>=63 | T.id==20 | T.id==21)==0));
assert(all(T.published(T.id>=4 & T.id<=9)==1700));
assert(sum(T.usable)==720 && ~any(T.outside | T.under));
assert(height(tab('mechanism85c'))==45 && height(tab('quantization85c'))==9 && height(V)==27);
base=V.arm==1 & V.speed>0;fine=V.arm==2 & V.speed>0;
assert(all(abs(V.scale_pct(fine))<abs(V.scale_pct(base))) && max(abs(V.scale_pct(base)))>6);
link=get('linked85c');r=tab('linked85c');bad=r.fault~=0;
assert(link.count==48 && link.frames==163200 && height(r)==48 && height(unique(r(:,{'mode','id'})))==48);
assert(link.discreteDifferences==0 && link.navMax<1e-7 && link.carrierMax<1e-8);
assert(nnz(bad)==6 && all(r.duringFaultUsable(bad)==0 & r.badDuring(bad)==r.occupancy(bad)));
assert(all(r.firstCode(bad)==r.fault(bad)) && all(r.recovery(bad)==1) && ~any(r.stillBad));
assert(~any(r.lastValid(r.id>=63)) && all(r.eligible==1700));
t=tab('thermal86');x=tab('thermal86_fault');
assert(height(t)==36 && all(t.maxErr_C<.5 & t.tailQ_pct<1 & t.eligible>0 & abs(t.phaseResidual_deg)<.05));
assert(all(t.validDiff==0 & t.continuous<1e-7 & t.capDiff<1e-10 & t.apDifference<1e-10));
assert(height(x)==12 && all(x.validDiff==0 & x.maxDiff<1e-7) && all(abs(x.tempBias_C(x.common_Hz~=0))>.5));
B=get('bound86_summary');U=tab('bound86_holdout');S=tab('bound86_fault');H=B.holdout;
assert(height(U)==144 && height(S)==9 && sum(U.pairs)==H.pairs && H.pairs==H.covered && H.staticSame<H.pairs);
assert(H.total==864 && H.newWrong==0 && H.newReject>0 && H.newMiss>0 && H.newBadUse>0);
assert(H.noUGranted+H.noUWritten==0 && H.allPairs>H.pairs);
assert(B.nativeFrames==346800 && sum([B.native.discrete])==0 && max([B.native.continuous])<1e-8);
assert(S.newWrong(strcmp(S.kind,'shared'))==8 && S.newReject(strcmp(S.kind,'disclosed'))==8);
assert(S.newWrong(strcmp(S.kind,'main'))==0 && S.oldWrong(strcmp(S.kind,'main'))==8);
result=struct('linkedFrames',link.frames,'worstMux_pct',max(abs(V.scale_pct(base))),...
    'fineMux_pct',max(abs(V.scale_pct(fine))),'worstThermal_C',max(t.maxErr_C),...
    'worstPhase_deg',max(abs(t.phaseResidual_deg)),'pairs',H.pairs,'unavailable',H.allPairs-H.pairs,...
    'correct',H.newCorrect,'wrong',H.newWrong,'reject',H.newReject,'miss',H.newMiss,'badUse',H.newBadUse);
disp(result)
end
