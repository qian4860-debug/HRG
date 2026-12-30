function run95_thermal(cache,dest,parts)
% 直接读定点整机的有效角、分段、方向输出，区分起始及锁定后。
% 76-port hybrid navigation. Score raw published flags, not replayed validity.
if nargin<3,parts=7:8;end
m='WA95_FixedCIC_Nav_N200';load_system(m);cl=onCleanup(@()close_system(m,0));
rows={};
for k=parts
 for slope=[-20 -10 10 20]
    name=sprintf('D%d_T%d.mat',k,slope);
    f=fullfile(cache,['nav' name]);src=load(fullfile(cache,name),'p','b','chip','dm');
    p=src.p;b=src.b;
    if isfile(f)
        x=load(f);assert(isequaln(x.p,p));
        r=x.r;mp=x.mp;valid=x.valid;epoch=x.epoch;motion=x.motion;
    else
        in=input95_pipe(m,p,b,src.chip,src.dm);
        cfg=names92(p,b.phase,frozen92(p.n91,b.unit),"clean");
        for a=fieldnames(cfg)',in=in.setVariable(a{1},cfg.(a{1}),'Workspace',m);end
        y=sim(in);[r,mp]=capture94(y,p.frames);
        valid=logical(y.yout.getElement(37).Values.Data(:));epoch=double(y.yout.getElement(39).Values.Data(:));
        motion=double(y.yout.getElement(65).Values.Data(:));
        assert(numel(valid)==p.frames+1 && all(isfinite(epoch+motion)));
        save(f,'r','mp','p','b','valid','epoch','motion');
    end
    I=r.t>0;assert(nnz(I)==p.frames && abs(r.temp(end)-(85-125*(slope<0)))<.1);
    ix=find(valid,1);if isempty(ix),ix=NaN;end
    post=I & r.t>=(ix-1)/1700;
    z=r.temp>=84 & mp.pilotValid>0;M=I & r.thermalOK>0;
    A=1e6*(mp.fitA/p.pa-1);B=1e6*(mp.fitB/p.pb-1);
    rows{end+1}=struct('chip',src.chip,'slope',slope,'Q',p.Q,'T0',p.tempC,'Tend',r.temp(end),...
        'frames',p.frames,'angleValid',nnz(valid(I)),'first_s',(ix-1)/1700,'lostAfterLock',nnz(post & ~valid),...
        'epoch',max(epoch),'pilotValid',nnz(mp.pilotValid(I)),'thermalOK',nnz(M),'alarm',nnz(mp.delayAlarm(I)),...
        'alarmLocked',nnz(mp.delayAlarm(post)),'clips',sum(r.clips),'fls',nnz(motion(I)),...
        'rmsTempError',sqrt(mean((r.temp86(M)-r.temp(M)).^2)),'hotFrames',nnz(z),'hotRmsPPM',sqrt(mean([A(z);B(z)].^2)),...
        'hotDiffRmsPPM',sqrt(mean(((A(z)-B(z))/2).^2)),'hotMaxPPM',max([NaN;abs(A(z));abs(B(z))],[],'omitnan'),...
        'strict',double(all(valid(I)) && ~any(mp.delayAlarm(I))),...
        'afterLock',double(any(post) && all(valid(post)) && ~any(mp.delayAlarm(post)))); %#ok<AGROW>
    fprintf('D Q=%d slope=%d angle=%d/%d alarm=%d\n',p.Q,slope,nnz(valid(I)),p.frames,nnz(mp.delayAlarm(I)));
 end
end
if isequal(parts,7:8),writetable(struct2table([rows{:}]),fullfile(dest,'thermal95_nav.csv'));end
end
