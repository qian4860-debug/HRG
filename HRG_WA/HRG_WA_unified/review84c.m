function tableOut=review84c()
% 第84号第三阶段开发集与历史回归复核。新机电盲验另见 review84c_holdout。只读本机提交的 CSV 和 JSON，不运行物理仿真或重写结果。
here=fullfile(fileparts(mfilename('fullpath')),'tests');
loadResult=@(name)jsondecode(fileread(fullfile(here,[name '.json'])));
s=loadResult('summary84c');c=loadResult('challenge84c');h=loadResult('health84c');
r=loadResult('native84c');
old=loadResult('legacy84c');f=loadResult('release84c');
assert(h.native.runs==15 && h.native.statusMismatches==0 && h.lowActive.alarms==0);
assert(r.outputs==36 && r.runs==50 && r.maxError<1e-7);
for j=1:numel(r.exact),assert(r.errors.(r.exact{j})==0);end
assert(h.cycle3Count.passedInWindow==0 && h.cycle3Reply.passedInWindow==0);
assert(h.cycle16FreshCount.passedInWindow==24 && h.cycle3BeforeFork.passedInWindow==47);
T=readtable(fullfile(here,'scores84c.csv'),'TextType','string');
assert(height(T)==1344 && all(T.expected==T.right+T.miss+T.wrong+T.reject));
ix={T.set==1&T.dev==1,T.set==1&T.dev==0,T.set==2,T.set==3,T.set==4};
groups={'dev','holdout','blind','extra','fresh'};keys={'v84b','v84c'};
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
assert(s.fresh.v84c.same==f.adaptive.correct && f.eligibleBlank==136 && all(f.guardedBlank==425));
assert(f.adaptive.correct-f.fixed425.correct==f.addedCorrect-f.lostCorrect && f.addedCorrect>f.lostCorrect);
assert(old.v84c.h79_27.total==1296 && old.v84c.meetsExtraLimit && old.v84c.meetsSmokeCoverage);
for tag={'freeze','dither','noise','unlock','stale'}
    v=c.(tag{1}).v84c;assert(v.reject==144 && v.right==144 && v.wrong==0);
end
q=c.resampled;assert(q.expected==q.correct+q.wrong+q.reject+q.miss);
a=readtable(fullfile(here,'challenge84c.csv'),'TextType','string');
assert(height(a)==q.runs && sum(a.correct)==q.correct && sum(a.badFused)==q.badFused);
assert(q.cleanTriggers==0 && q.wrong==0 && q.badFused==0);
t=readtable(fullfile(here,'legacy84c_tracks.csv'),'TextType','string');
h=t(startsWith(t.dataset,"timing79") & t.kind~="clean",:);
assert(height(h)==old.v84c.h79_27.total && sum(h.motionHit)==old.v84c.h79_27.motionHit);
tableOut=struct2table(row);disp(tableOut);
fprintf('Noise replay: %d/%d correct, %d misses, %d ambiguous, %d wrong, %d extra triggers, %d bad entries fused.\n',...
    q.correct,q.expected,q.miss,q.reject,q.wrong,q.extra,q.badFused);
end
