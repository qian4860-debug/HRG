function link93(cache,n,project,dest,units)
% 30 carrier outputs against stand-alone native SLX, 38 navigation outputs
% against MATLAB and four scalar probe outputs against the MATLAB estimator.
if nargin<5,units=[50 100];end
m=sprintf('WA93_Nav_N%d',n);
assert(~bdIsLoaded(m));load_system(m);
done=onCleanup(@()close_system(m,0));
keys=strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold bias probeCode cmValid common domain witnessCV witnessW3 reference_mHz qualified profileReason correction motion motionValid slow localDf');
cont=strsplit('df angle_corr rate80 rate480 angle_rad bound_rad U86 residual86 bias common witnessCV witnessW3 reference_mHz correction slow localDf');
disc=strsplit('clips cvValid thermalOK active');
keys=[keys {'fitA','fitB','phaseDelta','pairOK'}];cont=[cont {'fitA','fitB','phaseDelta'}];
for unit=units
 rows={};checks={};
 % order by group so that reversal exercises run after static checks
 plan=[1 0 0 -1;1 1 0 1;7 0 1 0;8 0 0 0;9 0 1 1;10 0 1 -1;10 0 0 0;10 0 0 0;11 double(unit==100) 0 1];
 for idx=[9 1:8]
   g=plan(idx,1);ef=plan(idx,2);track=plan(idx,3);j=plan(idx,4);
   scenario="clean";
   if idx==7,scenario="missing";elseif idx==8,scenario="packet";end
   [p,b]=case93(n,unit,g,j);
   [in,z]=input93(m,p,b,ef,track,scenario);
   y=sim(in);v=y.yout;assert(v.numElements==72);
   x=load93(cache,n,unit,g,ef,track,j);r=x.r;
   [o,num]=replay93(x,project,scenario);
   [o.fitA,o.fitB,o.phaseDelta,o.pairOK]=track93_phase(p,z.ia,z.qa,z.ib,z.qb,r.predC,r.thermalOK);
   names=fieldnames(r);names=names(2:end);assert(numel(names)==30);
   for k=1:72
     if k<=30,key=names{k};a=r.(key);di=ismember(key,disc);
     else,key=keys{k-30};a=o.(key);di=~ismember(key,cont);end
     d=double(v.getElement(k).Values.Data(:));a=double(a(:));
     assert(numel(d)==p.frames+1 && numel(a)==p.frames+1 && all(isfinite(a+d)),key);
     e=max(abs(a-d));neq=nnz(a~=d);
     rows{end+1}=struct('n',n,'unit',unit,'id',idx,'g',g,'ef',ef,'track',track,'scenario',scenario,...
       'port',k,'key',string(key),'frames',numel(a),'discrete',double(di),'maxAbs',e,'diff',neq,...
       'pass',double((di && neq==0) || (~di && e<1e-7))); %#ok<AGROW>
     if ~rows{end}.pass,fprintf('Mismatch %d %s %.7g %d\n',idx,key,e,neq);end
   end
   if idx==7,assert(~any(o.angleValid | o.motion));end
   if idx==8,assert(~any(o.angleValid(1488:2337) | o.motion(1488:2337)));end
   checks{end+1}=struct('id',idx,'g',g,'scenario',scenario,'qualified',o.qualified(end),...
      'valid',sum(o.angleValid),'published',nnz(o.motion),'endValid',o.angleValid(end),'epoch',o.epoch(end),'ols80',num.fastDirect,'ols480',num.slowDirect,'changed',num.changed); %#ok<AGROW>
   fprintf('NAV93 %d %d id%d\n',n,unit,idx);
 end
 D=sortrows(struct2table([rows{:}]),{'id','port'});writetable(D,fullfile(dest,sprintf('linked93_%d_%d.csv',n,unit)));
 writetable(sortrows(struct2table([checks{:}]),'id'),fullfile(dest,sprintf('status93_%d_%d.csv',n,unit)));
 assert(all(D.pass==1));
end
end
