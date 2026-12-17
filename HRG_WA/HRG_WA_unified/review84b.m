function tableOut=review84b()
% 第84号第二阶段快速复核。只读本机提交的 CSV 和 JSON，不运行物理仿真或重写结果。
here=fullfile(fileparts(mfilename('fullpath')),'tests');
loadResult=@(name)jsondecode(fileread(fullfile(here,[name '.json'])));
s=loadResult('summary84b');c=loadResult('challenge84b');h=loadResult('health84b');
r=loadResult('native84b');g=loadResult('strict84b');a=loadResult('anchor84b');
old=loadResult('legacy84b');f=loadResult('direction84b_native');
assert(g.count==18 && g.non_scalar+g.matrix_gains+g.forbidden==0);
assert(r.outputs==36 && r.runs==50 && r.maxError<1e-7);
for j=1:numel(r.exact),assert(r.errors.(r.exact{j})==0);end
assert(a.passed && sum([a.persistent.badFused])==0 && all(f.discreteErrors==0));
assert(h.native.mismatches==0 && h.normal.falseTrips==0 && h.noise.neverDetected==0);
T=readtable(fullfile(here,'scores84b.csv'),'TextType','string');
assert(height(T)==1344 && all(T.expected==T.right+T.miss+T.wrong+T.reject));
ix={T.set==1&T.dev==1,T.set==1&T.dev==0,T.set==2,T.set==3,T.set==4};
groups={'dev','holdout','blind','extra','fresh'};keys={'v84','v84b'};
for i=1:numel(groups)
    for j=1:2
        d=s.(groups{i}).(keys{j});u=T(ix{i} & T.arm==j,:);
        for field={'right','extra','expected','wrong','miss','same','moving','reverse','staticBad','mixedZero','endOff'}
            n=field{1};assert(sum(u.(n))==d.(n));
        end
        if j==2,assert(d.right==d.expected && d.extra==0 && d.badFused==0 && ...
                d.staticBad==0 && d.reverse==0 && d.endOff==0);end
        row(2*i-2+j)=struct('group',string(groups{i}),'arm',string(keys{j}),...
            'right',d.right,'expected',d.expected,'samePct',100*d.sameRate,'stillBad',d.staticBad,...
            'mixedZero',d.mixedZero,'reverse',d.reverse,'anglePct',100*d.angleRate); %#ok<AGROW>
    end
end
assert(s.holdout.v84b.sameRate>s.holdout.v84.sameRate && s.holdout.v84b.mixedZero<s.holdout.v84.mixedZero);
assert(old.v84b.h79_27.total==1296 && old.v84b.meetsExtraLimit && old.v84b.meetsSmokeCoverage);
for tag={'freeze','dither','noise','unlock','stale'}
    v=c.(tag{1}).v84b;assert(v.reject==144 && v.right==144 && v.wrong==0);
end
q=c.resampled;assert(q.expected==q.correct+q.wrong+q.reject+q.miss);
a=readtable(fullfile(here,'challenge84b.csv'),'TextType','string');
assert(height(a)==q.runs && sum(a.correct)==q.correct && sum(a.badFused)==q.badFused);
tableOut=struct2table(row);disp(tableOut);
fprintf('Noise replay: %d/%d correct, %d misses, %d ambiguous, %d wrong, %d extra triggers, %d bad entries fused.\n',...
    q.correct,q.expected,q.miss,q.reject,q.wrong,q.extra,q.badFused);
end
