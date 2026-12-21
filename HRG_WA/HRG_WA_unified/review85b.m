function report=review85b(folder)
% 快速核查。越界、共同失效和标度失配随结果一并保留，不用缺发掩盖误差。
if nargin<1,folder=fullfile(fileparts(mfilename('fullpath')),'tests');end
get=@(name)jsondecode(fileread(fullfile(folder,[name '.json'])));
tab=@(name)readtable(fullfile(folder,[name '.csv']));
z=get('linked85b');a=get('strict85b');c=get('pilot86');v=get('probe86');o=get('onset86');
pressure=tab('activity85b');assert(height(pressure)==11 && sum(pressure.differences)==0 ...
    && all(pressure.newTrips(1:3)==0) && isequal(pressure.lastCode(4:11)',[6 6 7 9 1 0 6 7]));
x=tab('cases85b');g=tab('motion85b');h=tab('extreme85b');r=tab('linked85b');s=tab('transfer85b');
assert(a.count>=9 && a.forbidden+a.matrix_gains+a.non_scalar==0);
assert(z.frames==163200 && z.count==48 && z.carrierMax<1e-8 && z.navMax<1e-7 && z.discreteDifferences==0);
assert(height(r)==48 && sum(r.frames)==z.frames && sum(r.mismatches)==0);
assert(c.frames==17010 && c.maxNativeError<1e-10 && v.frames==724203 && v.discreteMismatches==0);
assert(sum(x.legacyActivity)==144 && sum(x.healthTrips)==0 && sum(x.probeAlarm)==0);
assert(height(x)==54 && height(h)==6 && height(g)==9 && height(s)==6);
assert(height(unique(x(:,{'mode','id'})))==54 && height(unique(r(:,{'mode','id'})))==48);
assert(all(h.settle_ms<300 & h.tailWorst_pct<5 & h.clips==0));
assert(all(x.angleValid(x.domain==0)==0) && nnz(x.domain==0)==6 && all(x.domain(x.id<=9)==1700));
assert(all(x.angleValid(x.id<=9)==1700) && sum(x.stillWrong(x.id<=9))==0);
assert(all(s.newAngle==1700) && sum(s.newWrong)==0 && sum(s.wrongStill)==4437);
bad=r.fault~=0;assert(nnz(bad)==6 && all(r.firstCode(bad)==r.fault(bad)) && ...
    all(r.badDuring(bad)==r.occupancy(bad)) && all(r.recovery(bad)==1));
assert(o.cleanAlarms==0 && o.latch.immediate==96 && o.latch.unflagged==0 && o.latch.wrong==0);
report=struct('frames',z.frames,'maxAbs',z.navMax,'discrete',z.discreteDifferences,...
    'stillOld',sum(s.wrongStill),'stillNew',sum(s.newWrong),'published',sum(s.newAngle),...
    'worstAmplitude_pct',max(h.tailWorst_pct),'worstScale_pct',max(g.diffError_pct),...
    'sameDirection',sum(g.same),'movingFrames',3400*height(g),'reverse',sum(g.reverse),...
    'probeTrips',sum(x.probeAlarm),'legacyActivity',sum(x.legacyActivity),'newActivity',sum(x.healthTrips),...
    'latchImmediate',o.latch.immediate,'latchAbstentions',o.latch.reject,...
    'missedBeforePilot',o.beforePilot.unflagged,'missedBoth',o.bothInputs.unflagged);
disp(report)
end
