function A=audit90_tables91(src,dest)
% 第91号对第90号机读汇总逐项重算。只读第90号证据，不声称从原始波形重算。
% 缺失的角有效数/旧窗正确数记为NaN。连续量保持原精度，不先四舍五入。
if nargin<1,src=fileparts(mfilename('fullpath'));end
if nargin<2,dest=fileparts(mfilename('fullpath'));end
if ~isfolder(dest),mkdir(dest);end
rd=@(n)readtable(fullfile(src,[char(n) '.csv']),'TextType','string','VariableNamingRule','preserve');
prot=jsondecode(fileread(fullfile(src,'protocol90.json')));g=prot.gates;
n=g.steadyGood_1p2_to_2p2s;assert(n==3400);
files=["pairs90_joint" "thermal90_ramps" "mimo90_closedloop" "results90_87opt" "results90_88opt"];
counts=[38 16 4 8 22];rows=cell(numel(files),1);
for k=1:numel(files)
    z=rd(files(k));N=height(z);assert(N==counts(k));
    if k<=3
        group=z.group;label=z.label;valid=z.valid_steady;early=z.good_1to2s;
        assert(all(isfinite(valid)) && all(valid>=0 & valid<=5100));
    else
        group=repmat("Opt87",N,1);if k==5,group(:)="Opt88";end
        label=z.("case");valid=nan(N,1);early=valid;
    end
    assert(numel(unique(label))==N && all(isfinite(z.zero)) && all(isfinite(z.scale)));
    freq=z.good_steady+z.reverse;
    count=[z.falseStatic z.good_steady z.reverse z.clips];
    assert(all(isfinite(count) & count>=0 & fix(count)==count,'all') && all(freq<=n & z.falseStatic<=1700));
    okZero=abs(z.zero)<=g.zeroAbs_urad_s;
    errPct=100*(z.scale-1);okScale=abs(z.scale-1)<=g.scaleErr_pct/100;
    noBad=(z.falseStatic==g.falseStatic & z.reverse==g.reverse & z.clips==g.clips);
    ok=okZero & okScale & noBad & z.good_steady==n;
    % 先独立判定，再对照作者 pass。角有效帧不在原协议判据内。
    rows{k}=table(repmat(files(k),N,1),group,label,repmat(1.2+0.3*(k==4),N,1),...
        z.zero,errPct,z.falseStatic,z.reverse,z.clips,early,z.good_steady,n-freq,valid,...
        double(okZero),double(okScale),double(noBad),double(ok),z.pass,...
        'VariableNames',{'source','group','label','windowStart_s','zero_urad_s','scaleErr_pct',...
        'falseStatic','reverse','clips','good12','goodSteady','abstain','validSteady',...
        'zeroOK','scaleOK','noFalseRevClip','recomputed','archived'});
end
V=vertcat(rows{:});writetable(V,fullfile(dest,'audit90_rows91.csv'));
names=unique(V.group,'stable');groups=cell(numel(names),1);
for j=1:numel(names)
    s=V(V.group==names(j),:);m=height(s);
    groups{j}=struct('group',names(j),'rows',m,'maxAbsZero',max(abs(s.zero_urad_s)),...
        'zeroAt101',nnz(abs(s.zero_urad_s)<=1.01),'zeroPass',sum(s.zeroOK),...
        'maxAbsScalePct',max(abs(s.scaleErr_pct)),'scalePass',sum(s.scaleOK),...
        'noFalseRevClip',sum(s.noFalseRevClip),'goodSteady',sum(s.goodSteady),...
        'reverse',sum(s.reverse),'abstain',sum(s.abstain),'available',n*m,...
        'validMissing',nnz(isnan(s.validSteady)),'angleFull',nnz(s.validSteady==5100),...
        'recomputed',sum(s.recomputed),'disagreements',nnz(s.recomputed~=s.archived));
end
A=struct2table(vertcat(groups{:}));writetable(A,fullfile(dest,'audit90_groups91.csv'));
assert(all(A.disagreements==0) && all(A.goodSteady+A.reverse+A.abstain==A.available));
% 对照45度。第89号使用(1,2]秒，第90号使用(1.2,2.2]秒。不能从这两个汇总值推断因果倍数。
P=rd('pairs89');s=V(V.label=="M2_elec_b45",:);assert(height(s)==1);
L=rd('linked90');c=unique(L.("case"));assert(numel(c)==5 && height(L)==150);
for k=1:numel(c)
    v=L(L.("case")==c(k),:);assert(numel(unique(v.port))==30 && height(v)==30 && all(v.n==3741));
end
assert(all(isfinite(L.maxAbs)) && all(ismember(L.discrete,[0 1])));
w=136;K=204;h=1700*12*((0:w-1)-(w-1)/2)/(w*(w*w-1));j=rd('pairs90_joint');
sig=j.readStdAfter2phi(j.label=="M2_elec_b45");
% 两个白噪声近似，仅用于诊断，不能替代逐帧门控追踪。
B=table(P.zero(P.id==30),P.zero(P.id==43),s.zero_urad_s,s.good12,s.goodSteady,...
    sig*norm(h),sig*norm(conv(h,ones(1,K)/K)),numel(c),numel(unique(L.port)),...
    sum(L.n),sum(L.neq(L.discrete==1)),max(L.maxAbs(L.discrete==0)),...
    'VariableNames',{'zero89id30','zero89id43','zero90at45','good12','goodSteady',...
    'sigma80White','sigma204White','linkedCases','linkedPorts','linkedSamples','discDiff','maxCont'});
writetable(B,fullfile(dest,'audit90_checks91.csv'));
assert(B.discDiff==g.parityNavDiscreteDiff && B.maxCont<g.parityNavContMax);
end
