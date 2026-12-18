function tableOut=review84c_holdout(folder)
% 无缓存复核。比对协议散列、逐边沿与逐轨数据、端点压力和原生一致性结果。
% 这里只核账，所有错判、漏检、拒判与角中断数量均如实返回。
here=fileparts(mfilename('fullpath'));
if nargin<1,folder=here;end
old=path;done=onCleanup(@()path(old));
addpath(fullfile(fileparts(here),'fixtures'));
[p,sha]=protocol84c_holdout();
get=@(name)jsondecode(fileread(fullfile(folder,['holdout84c_' name '.json'])));
% 临时复验目录优先读取同次运行的物理配对证据。仓内默认位置位于 fixtures。
evidenceFile=fullfile(folder,'holdout84c_evidence.json');
if ~isfile(evidenceFile),evidenceFile=fullfile(fileparts(here),'fixtures','holdout84c_evidence.json');end
evidence=jsondecode(fileread(evidenceFile));
s=get('score');n=get('native');z=get('aperture');
for item={s,n,z,evidence},assert(strcmp(item{1}.protocolSHA256,sha));end
assert(evidence.matched==36 && evidence.clips+evidence.invalid+evidence.referenceDifferences==0);
assert(evidence.maxRefError_mHz<1e-9 && sum(evidence.lagHistogram)==36*47);
assert(evidence.source.sharedCodeEqual && strcmp(evidence.source.sharedCodeSHA256,...
    '6492bff8687ec0c99e890a6feb27891bf568638ed1add0d2f0fdafd7665b48dd'));
read=@(name)readtable(fullfile(folder,['holdout84c_' name '.csv']),'TextType','string');
T=read('tracks');E=read('edges');A=read('aperture');
names={'v84b','v84c'};
if ~isfield(s,'v84c')
    names={'v84b'};
else
    O=read('onset');onset=get('onset');
    assert(strcmp(onset.protocolSHA256,sha) && height(O)==768);
end
assert(height(T)==144*numel(names) && height(E)==864*numel(names) && height(A)==144*numel(names));
for i=1:numel(names)
    method=names{i};r=s.(method);v=n.(method);
    t=T(T.method==method,:);e=E(E.method==method,:);
    assert(v.frames==6*p.frames && v.traces==6 && v.prefixes==18 && v.maxError<=1e-7);
    assert(v.prefixMismatches==0 && v.discreteMismatches==0);
    w=v.postHoc;
    e0=e(e.row==w.row & e.kind==w.arm & e.noiseRep==w.noiseRep & e.group==w.group,:);
    assert(w.discreteMismatches==0 && w.maxError<=1e-7 && height(e0)==2);
    assert(isequal(e0.code,w.signal.code) && isequal(e0.arrival,w.arrival));
    if isfield(s,'v84c')
        for j=1:numel(onset.modes)
            k=onset.modes{j};
            for z0=1:numel(onset.offsets)
                a=O(O.method==method & O.mode==k & O.offset==onset.offsets(z0),:);
                u=onset.(method).(k)(z0);assert(height(a)==24 && u.replays==height(a));
                for f=a.Properties.VariableNames(6:end),assert(u.(f{1})==sum(a.(f{1})));end
            end
        end
    end
    for k=1:numel(v.exact),assert(v.error.(v.exact{k})==0);end
    assert(all(e.correct+e.wrong+e.miss+e.reject==1));
    assert(all(e.correct==(e.code==e.target)) && all(e.wrong==(e.code==-e.target)));
    assert(all(e.miss==(e.trigger==0)) && all(e.reject==(e.trigger==1 & e.code==0)));
    assert(all(e.badFirstFused==(e.side==1 & e.target==-1 & e.fused==1)));
    assert(all(e.lag>=0 & e.lag<=20 & e.arrival-e.t1==e.lag));
    assert(r.tracks==height(t) && r.edges.expected==height(e));
    for f=t.Properties.VariableNames(7:end-1),assert(r.(f{1})==sum(t.(f{1})));end
    for f={'correct','wrong','miss','reject','badFirstFused','faultFront'}
        assert(r.edges.(f{1})==sum(e.(f{1})));
        for j=1:4
            assert(r.byWidth.(p.pulseGroups{j}).(f{1})==sum(e.(f{1})(e.group==j)));
        end
    end
    for j=1:3
        a=A(A.method==method & A.step==j,:);assert(height(a)==48);
        for f=a.Properties.VariableNames(5:end),assert(z.(method)(j).(f{1})==sum(a.(f{1})));end
    end
    % 零抖动对照必须等于主盲验的第 2 组噪声结果，不能使用不同的基线。
    for f={'correct','wrong','miss','reject','badFirstFused','faultFront'}
        assert(z.(method)(1).(f{1})==r.byNoise(2).edges.(f{1}));
    end
    for f={'moving','same','reverse','staticBad','angle','post','endOff'}
        assert(z.(method)(1).(f{1})==r.byNoise(2).(f{1}));
    end
    rows(i)=struct('method',string(method),'right',r.edges.correct,'wrong',r.edges.wrong,...
        'reject',r.edges.reject,'miss',r.edges.miss,'badFirstFused',r.edges.badFirstFused,...
        'samePct',100*r.sameRate,'reverse',r.reverse,'anglePct',100*r.angleCoverage,...
        'endOff',r.endOff,'nativeMax',v.maxError); %#ok<AGROW>
end
tableOut=struct2table(rows);disp(tableOut);
end
