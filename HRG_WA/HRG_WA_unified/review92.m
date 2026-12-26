function r=review92(dest)
% 快速只读检查，性能未达标保留原分数，不以审查通过代替性能通过。
if nargin<1,dest=fullfile(fileparts(mfilename('fullpath')),'tests');end
get=@(name)readtable(fullfile(dest,[name '.csv']),'VariableNamingRule','preserve','TextType','string');
S=jsondecode(fileread(fullfile(dest,'strict92.json')));
J=jsondecode(fileread(fullfile(dest,'strictAll92.json')));
assert(S.count==8 && J.count>=93 && S.forbidden+S.non_scalar+S.matrix_gains+J.forbidden+J.non_scalar+J.matrix_gains==0);
assert(all(ismember({S.models.name},{J.models.name})));
Q=get('profile92_native');assert(height(Q)==280 && all(Q.equal==1));
R=get('profile92_table');assert(height(R)==216 && nnz(R.scenario=="clean" & R.ok==1)==24);
fault=~ismember(R.scenario,["clean","allCommon"]);
assert(nnz(fault)==168 && ~any(R.ok(fault)) && nnz(R.scenario=="allCommon" & R.ok==1)==24);
D=get('direction92_dynamic');assert(sum(D.samples)==61200 && all(D.discDiff==0) && all(D.maxSlowDiff<1e-7));
checks=0;e=0;total=table;ef=table;oldRms=[];newRms=[];
for n=[200 256]
    k=num2str(n);V=get(['linked92_' k]);H=get(['faults92_' k]);
    assert(height(H)==20 && height(V)==20*68 && isequal(V.port,repmat((1:68)',20,1)));
    assert(all(V.frames==3741) && all(V.pass==1) && all(V.diff(V.discrete==1)==0));
    e=max(e,max(V.maxAbs));checks=checks+sum(V.frames);
    VE=get(fullfile('EF92',['linked92_' k]));HE=get(fullfile('EF92',['faults92_' k]));
    assert(height(HE)==16 && height(VE)==16*68 && isequal(VE.port,repmat((1:68)',16,1)));
    assert(all(VE.frames==3741) && all(VE.pass==1) && all(VE.diff(VE.discrete==1)==0));
    assert(~any(HE.intervalValid(HE.scenario=="packet")+HE.intervalSent(HE.scenario=="packet")));
    e=max(e,max(VE.maxAbs));checks=checks+sum(VE.frames);
    q=ismember(H.scenario,["missing","wrong","stale"]);bad=H.scenario=="packet";
    assert(nnz(q)==6 && nnz(bad)==2 && all(H.valid(q)+H.sent(q)+H.qualified(q)==0));
    assert(all(H.intervalValid(bad)+H.intervalSent(bad)==0 & H.recovered(bad)==1 & H.epoch(bad)>=2));
    for unit=[50 100]
        key=sprintf('%d_%d',n,unit);A=get(['train92_' key]);
        F=jsondecode(fileread(fullfile(dest,['fit92_' key '.json'])));
        assert(isequal(A.id,(1:48)') && F.rank==25 && F.cond<100 && abs(F.gain-1)<.1);
        assert(all(A.motion(1:40)==0) && all(abs(A.motion(41:end))==40));
        assert(max(abs(A.joint/F.gain-A.scaled))<1e-8);
    end
    P=get(['pairs92_' k]);T=get(['traces92_' k]);check(P,T);
    B=get(fullfile('EF92',['pairs92_' k]));U=get(fullfile('EF92',['traces92_' k]));check(B,U);
    assert(isequal(T(:,1:10),U(:,1:10)) && isempty(intersect(A.seed,T.seed)));
    total=[total;P];ef=[ef;B]; %#ok<AGROW>
    Y=get(['phase92_' k]);assert(height(Y)==96 && sum(Y.windows)==768 && max(Y.maxNew_mHz)<1e-7);
    L=get(['repeat92_' k]);assert(height(L)==36);
    for unit=[50 100]
        for seed=52001:52003
            x=L(L.unit==unit & L.seed==seed,:);assert(height(x)==6);
            a=x.rate(x.seconds==1);b=x.rate(x.seconds==3);
            oldRms(end+1)=((a(3)-a(1))/20-1)*100; %#ok<AGROW>
            newRms(end+1)=((b(3)-b(1))/20-1)*100; %#ok<AGROW>
        end
    end
end
assert(e<1e-7 && checks==72*68*3741);
r=struct('models',S.count,'allModels',J.count,'sampleChecks',checks,'maxAbs',e,'discreteDiff',0,...
    'profileCommonMiss',nnz(R.scenario=="allCommon" & R.ok==1),...
    'newSeedScaleRmsPct',[sqrt(mean(oldRms.^2)) sqrt(mean(newRms.^2))],...
    'base',scores(total),'ef',scores(ef));
disp(r);disp(r.base);disp(r.ef);
end

function s=scores(P)
s=struct('groups',height(P),'pass',sum(P.pass),'zeroPass',nnz(abs(P.zero)<=2),...
    'scalePass',nnz(abs(P.scale-1)<=.02),'directionPass',nnz(P.good==3400),...
    'RMS',sqrt(mean([P.base P.static P.thermal P.joint P.zero].^2)),...
    'scaleRmsPct',100*sqrt(mean((P.scale-1).^2)),...
    'legacy',sum(P.legacyGood),'motion',sum(P.good),'reverse',sum(P.reverse),...
    'falseStatic',sum(P.falseStatic),'valid',sum(P.valid));
end

function check(P,T)
assert(height(P)==32 && height(T)==96 && all(isfinite(T.rate)) && all(isfinite(P.scale)));
assert(isequal(P.group,repmat((1:16)',2,1)) && isequal(T.id,repmat((49:96)',2,1)));
for k=1:height(P)
    a=P(k,:);z=T(T.unit==a.unit & T.group==a.group,:);
    assert(isequal(z.omega,[-10;0;10]) && all(z.seed==a.seed));
    assert(abs(a.zero-z.rate(2))<1e-8 && abs(a.scale-(z.rate(3)-z.rate(1))/20)<1e-8);
    assert(abs(a.earlyZero-z.early(2))<1e-8 && abs(a.earlyScale-(z.early(3)-z.early(1))/20)<1e-8);
    assert(isequal([a.good a.falseStatic a.reverse a.valid a.clips a.legacyGood],...
        sum([z.good z.falseStatic z.reverse z.valid z.clips z.legacyGood])));
end
gate=abs(P.zero)<=2 & abs(P.scale-1)<=.02 & P.good==3400 & P.falseStatic+P.reverse+P.clips==0 & P.valid==5100;
assert(all(P.pass==gate));
end
