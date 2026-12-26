function D=link92(cache,n,project,dest,smoke,ef)
% 30 口对独立载波 SLX，38 口对 MATLAB。第 0 拍也参与比较。
if nargin<3,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<4,dest=fileparts(mfilename('fullpath'));end
if nargin<5,smoke=false;end
if nargin<6,ef=false;end
m=sprintf('WA92_Nav_N%d',n);fn='linked92_%d.csv';
if ef,m=sprintf('WA92_NavEF_N%d',n);end
assert(~bdIsLoaded(m));load_system(m);
done=onCleanup(@()close_system(m,0));
keys=strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold bias probeCode cmValid common domain witnessCV witnessW3 reference_mHz qualified profileReason correction motion motionValid slow localDf');
cont=strsplit('df angle_corr rate80 rate480 angle_rad bound_rad U86 residual86 bias common witnessCV witnessW3 reference_mHz correction slow localDf');
disc=strsplit('clips cvValid thermalOK active');
rows={};checks={};units=[50 100];
if smoke,units=50;end
for unit=units
    fit=frozen92(n,unit);
    ids=[49 50 51 53 56 59 50 50 50 50];
    tests=[repmat("clean",1,6) "wrong" "stale" "missing" "packet"];
    if ef
        ids=[49 50 51 53 56 59 77 50];
        tests=[repmat("clean",1,7) "packet"];
    end
    if smoke,ids=1;tests="clean";end
    for j=1:numel(ids)
        id=ids(j);scenario=tests(j);
        x=trace92(cache,n,unit,id);p=x.p;r=x.r;
        if scenario=="wrong"
            if unit==50,idx=29;else,idx=2;end
            [q,src]=case91(n,idx,0);w=p;w.splitCal=q.splitCal;w.slopeCal=q.slopeCal;
            assert(~bdIsLoaded(src));load_system(src);shut=onCleanup(@()close_system(src,0));
            r=capture91(sim(input91(src,w,2)),w.frames);clear shut
        end
        in=input92(m,p,x.b.phase,fit,scenario);
        v=sim(in);y=v.yout;assert(y.numElements==68);
        o=replay92(r,project,fit,p,x.b.phase,scenario);
        invalid=1488:2337;gaps=nnz(o.angleValid(invalid));hits=nnz(o.motion(invalid));
        checks{end+1}=struct('n',n,'unit',unit,'id',id,'scenario',scenario,'qualified',o.qualified(end),...
            'reason',o.profileReason(end),'valid',nnz(o.angleValid),'sent',nnz(o.motion),...
            'intervalValid',gaps,'intervalSent',hits,'recovered',o.angleValid(end),'epoch',o.epoch(end)); %#ok<AGROW>
        if scenario=="packet",assert(gaps+hits==0);end
        if ismember(scenario,["wrong" "stale" "missing"]),assert(~any(o.motion) && ~any(o.angleValid));end
        names=fieldnames(r);names=names(2:end);assert(numel(names)==30);
        for k=1:68
            if k<=30,key=names{k};a=r.(key);di=ismember(key,disc);
            else,key=keys{k-30};a=o.(key);di=~ismember(key,cont);end
            b=double(y.getElement(k).Values.Data(:));a=double(a(:));
            assert(numel(b)==3741 && numel(a)==3741 && all(isfinite(a+b)),key);
            e=max(abs(a-b));neq=nnz(a~=b);
            rows{end+1}=struct('n',n,'id',id,'unit',unit,'scenario',scenario,'omega',x.b.omega,'port',k,'key',string(key),'frames',numel(a),...
                'discrete',double(di),'maxAbs',e,'diff',neq,'pass',double((di && neq==0) || (~di && e<1e-7))); %#ok<AGROW>
            if ~rows{end}.pass,fprintf('Mismatch id%d %d %s %.6g %d\n',id,j,key,e,neq);end
        end
        fprintf('%s F%d id%d %s\n',m,unit,id,scenario);
    end
end
D=struct2table([rows{:}]);writetable(D,fullfile(dest,sprintf(fn,n)));
writetable(struct2table([checks{:}]),fullfile(dest,sprintf('faults92_%d.csv',n)));
assert(all(D.pass==1));
end
