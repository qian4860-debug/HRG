function score93(cache,n,project,dest,units,groups)
if nargin<5,units=[50 100];end
if nargin<6,groups=1:12;end
rows={};traces={};events={};
for unit=units
 for g=groups
  for option=0:1
   ef=option*(g<=6 || g>=11);track=option*(g>=7 && g<=10);
   if g>10
       x=load93(cache,n,unit,g,ef,track,1);
       [o,num]=replay93(x,project);
       events=[events,segments(x,o,ef,num)]; %#ok<AGROW>
       continue
   end
   for j=-1:1
    x=load93(cache,n,unit,g,ef,track,j);b=x.b;r=x.r;
    [o,num]=replay93(x,project);t=r.t;I=t>1.2 & t<=2.2;E=t>1 & t<=2;
    assert(nnz(I)==1700 && nnz(E)==1700);
    v=ols(o.angle_corr,t,I);d=o.motion(I);old=o.previous(I);e=o.motion(E);
    est=0;ok=0;err=0;late=0;
    if g>6
        a=x.a;ok=nnz(a.ok(I));err=max(a.err);
        offset=.5*(a.A/x.p.fcA0-a.B/x.p.fcB0);
        est=1e6*sqrt(mean((a.d(I)-offset(I)).^2));
        K=I & t<1.65;late=1e6*sqrt(mean((a.d(K)-offset(K)).^2));
    end
    traces{end+1}=struct('n',n,'unit',unit,'g',g,'ef',ef,'track',track,'beta',b.beta,'ramp',b.rate,...
      'seed',b.seed,'omega',10*j,'rate',v,'earlyRate',ols(o.angle_corr,t,E),...
      'valid',nnz(o.angleValid(I)),'ready',nnz(o.ready(I)),'clips',sum(r.clips),...
      'good',nnz(d==j & j~=0),'rev',nnz(d*j<0),'fls',nnz(d~=0 & j==0),...
      'oldGood',nnz(old==j & j~=0),'oldRev',nnz(old*j<0),'oldFls',nnz(old~=0 & j==0),...
      'earlyGood',nnz(e==j & j~=0),'earlyRev',nnz(e*j<0),'earlyFls',nnz(e~=0 & j==0),...
      'probeValid',ok,'maxProbeDiff',err,'direct80',num.fastDirect,'direct480',num.slowDirect,'changed',num.changed,...
      'rmsEstimatePPM',est,'preFlipPPM',late); %#ok<AGROW>
   end
   Z=struct2table([traces{end-2:end}]);
   s=(Z.rate(3)-Z.rate(1))/20;zero=Z.rate(2);
   common=abs(s-1)<=.02 && abs(zero)<=2 && sum(Z.valid)==5100 && sum(Z.clips)==0;
   pass=common && sum(Z.good)==3400 && sum(Z.rev+Z.fls)==0;
   prior=common && sum(Z.oldGood)==3400 && sum(Z.oldRev+Z.oldFls)==0;
   rows{end+1}=struct('n',n,'unit',unit,'g',g,'ef',ef,'track',track,'beta',b.beta,...
      'ramp',b.rate,'seed',b.seed,'zero',zero,'scalePct',100*(s-1),'valid',sum(Z.valid),...
      'good',sum(Z.good),'rev',sum(Z.rev),'fls',sum(Z.fls),'oldGood',sum(Z.oldGood),...
      'oldRev',sum(Z.oldRev),'oldFls',sum(Z.oldFls),'earlyGood',sum(Z.earlyGood),...
      'earlyFls',sum(Z.earlyFls),'earlyRev',sum(Z.earlyRev),'oldPass',double(prior),'pass',double(pass)); %#ok<AGROW>
  end
 end
 fprintf('Scored N%d / %d\n',n,unit);
end
parts={traces,rows,events};names={'traces','pairs','events'};
for k=1:3
 list=parts{k};
 if ~isempty(list),writetable(struct2table([list{:}]),fullfile(dest,sprintf('%s93_%d.csv',names{k},n)));end
end
end

function rows=segments(x,o,ef,num)
% First hit, first uninterrupted 50 ms, time after the last miss, late score.
rows={};b=x.b;fs=1700;edges=round(fs*[2.2 3.8 5.4 7 8.6]);targets=[-1 0 -1 1];
for k=1:4
 I=(edges(k)+1):edges(k+1);s=targets(k);
 for mode=92:93
    d=o.previous(I);if mode==93,d=o.motion(I);end
    right=(d==s);hit=find(right,1);if isempty(hit),hit=NaN;end
    certain=find(movsum(double(right),[84 0])==85,1);if isempty(certain),certain=NaN;end
    last=find(~right,1,'last');if isempty(last),last=0;end
    rows{end+1}=struct('n',b.n,'unit',b.unit,'group',b.id,'beta',b.beta,'ef',ef,'seed',b.seed,...
        'algorithm',mode,'event',k,'omega',10*s,'first_ms',1000*(hit-1)/fs,...
        'stable50_ms',1000*(certain-85)/fs,'settle_ms',1000*last/fs,...
        'opposite',nnz(s*d<0),'falseStop',nnz(s==0 & d~=0),'silent',nnz(s~=0 & d==0),...
        'lateOK',nnz(right(end-fs+1:end)),'valid',nnz(o.angleValid(I)),...
        'clips',sum(x.r.clips(I)),'direct80',num.fastDirect,'direct480',num.slowDirect,'changed',num.changed,...
        'rateLate',ols(o.angle_corr,x.r.t,I(end-fs+1:end))); %#ok<AGROW>
 end
end
end
function v=ols(a,t,I)
w=t(I);w=w-mean(w);v=1e6*(w'*a(I,:))/(w'*w);
end
