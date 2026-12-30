function score95_pipe(cache,dest,project,parts)
% 对逐帧载波记录计算配对零偏、标度、方向、极点和事件末秒指标。
% Read-only scoring of cached 38-port carrier data. No fitting here.
if nargin<4,parts=1:8;end
traces={};pairs={};events={};ramps={};bounds={};
for k=parts
 if k<=4
  for g=[1 6 7 8 9]
   for j=-1:1
    [r,m,o,p,b,chip,dm]=get(cache,sprintf('B%d_g%d_j%d',k,g,j),project);
    I=r.t>1.2 & r.t<=2.2;assert(nnz(I)==1700);
    [A,B]=pole(r,m,b,p);dif=(A-B)/2;
    z=I & r.t<1.65;d=o.motion(I);
    traces{end+1}=struct('chip',chip,'unit',b.unit,'g',g,'seed',b.seed,'beta',b.beta,'omega',10*j,...
      'rate',ols(o.angle_corr,r.t,I),'angleValid',nnz(o.angleValid(I)),'epoch',max(o.epoch),...
      'good',nnz(d==j & j~=0),'rev',nnz(d*j<0),'fls',nnz(j==0 & d~=0),'clips',sum(r.clips),...
      'pilotValid',nnz(m.pilotValid(I)),'delayAlarm',nnz(m.delayAlarm(I)),...
      'maxPolePPM',max(abs([A(I);B(I)])),'rmsPolePPM',rms0([A(I);B(I)]),...
      'diffRmsPPM',rms0(dif(I)),'preEdgeMaxPPM',max(abs([A(z);B(z)])),...
      'preEdgeDiffRmsPPM',rms0(dif(z)),'maxTau_ns',max(abs([m.tauA_ns(I);m.tauB_ns(I)])),...
      'meanErrA',mean(A(I)),'meanErrB',mean(B(I)),'dacMode',dm); %#ok<AGROW>
   end
   T=struct2table([traces{end-2:end}]);
   zero=T.rate(2);scalePct=100*((T.rate(3)-T.rate(1))/20-1);
   q=sum(T.angleValid);pub=sum(T.good);rev=sum(T.rev);fls=sum(T.fls);ep=max(T.epoch);clips=sum(T.clips);
   strict=abs(zero)<=2 && abs(scalePct)<=2 && q==5100 && pub==3400 && rev+fls+clips==0 && ep==1;
   pairs{end+1}=struct('chip',chip,'unit',b.unit,'g',g,'zero',zero,'scalePct',scalePct,...
     'angleValid',q,'good',pub,'rev',rev,'fls',fls,'epoch',ep,'clips',clips,'strict',double(strict),...
     'pilotValid',sum(T.pilotValid),'delayAlarm',sum(T.delayAlarm),'maxPolePPM',max(T.maxPolePPM),...
     'rmsPolePPM',rms0(T.rmsPolePPM),'diffRmsPPM',rms0(T.diffRmsPPM),...
     'preEdgeMaxPPM',max(T.preEdgeMaxPPM),'preEdgeDiffRmsPPM',rms0(T.preEdgeDiffRmsPPM)); %#ok<AGROW>
  end
  P=struct2table([pairs{end-4:end}]);z=P.g<=6;
  bounds{end+1}=struct('chip',chip,'unit',b.unit,'maxZero',max(abs(P.zero(z))),...
    'scaleRMS',rms0(P.scalePct(z)),'passBlind',double(all(abs(P.zero(z))<=2)&&rms0(P.scalePct(z))<.8),...
    'passPole',double(all(P.maxPolePPM(~z)<50 & P.pilotValid(~z)==5100)),...
    'passAngle',double(all(P.angleValid(~z)==5100)),'strictPairs',sum(P.strict)); %#ok<AGROW>
 elseif k<=6
  for g=11:12
   for dm=[0 2]
    [r,m,o,~,b,chip,~]=get(cache,sprintf('B%d_g%d_dm%d',k,g,dm),project);
    edges=round(1700*[2.2 3.8 5.4 7 8.6]);targets=[-1 0 -1 1];
    for e=1:4
     I=(edges(e)+1):edges(e+1);d=o.motion(I);s=targets(e);
     ok=d==s;right=ok & o.angleValid(I)>0;
     hit=first(ok)-1;stable=first(movsum(double(ok),[84 0])==85)-85;
     last=find(~ok,1,'last');if isempty(last),last=0;end
     L=I(end-1699:end);late=nnz(right(end-1699:end));
     events{end+1}=struct('unit',b.unit,'group',g,'chip',chip,'dacMode',dm,'event',e,'omega',10*s,...
       'first_ms',hit/1.7,'stable50_ms',stable/1.7,'settle_ms',last/1.7,'opposite',nnz(s*d<0),...
       'falseStop',nnz(s==0 & d~=0),'silent',nnz(s~=0 & d==0),'lateOK',nnz(ok(end-1699:end)),...
       'lateValidOK',late,'passTail',double(late==1700),'valid',nnz(o.angleValid(I)),...
       'rateLate',ols(o.angle_corr,r.t,L),'clips',sum(r.clips(I)),'alarms',nnz(m.delayAlarm(I))); %#ok<AGROW>
    end
   end
  end
 else
  for slope=[-20 -10 10 20]
   [r,m,o,p,b,chip,~]=get(cache,sprintf('D%d_T%d',k,slope),project);
   [A,B]=pole(r,m,b,p);I=r.t>0;assert(nnz(I)==p.frames);
   valid=o.angleValid>0;ix=first(valid);post=I & r.t>=(ix-1)/1700;
   z=r.temp>=84 & m.pilotValid>0;M=I & r.thermalOK>0;
   assert(abs(r.temp(end)-(85-125*(slope<0)))<.1);
   ramps{end+1}=struct('chip',chip,'slope',slope,'Q',p.Q,'T0',p.tempC,'Tend',r.temp(end),...
    'frames',p.frames,'angleValid',nnz(valid(I)),'first_s',(ix-1)/1700,'lostAfterLock',nnz(post & ~valid),...
    'epoch',max(o.epoch),'pilotValid',nnz(m.pilotValid(I)),'thermalOK',nnz(M),'alarm',nnz(m.delayAlarm(I)),...
    'alarmLocked',nnz(m.delayAlarm(post)),'clips',sum(r.clips),'fls',nnz(o.motion(I)),...
    'rmsTempError',rms0(r.temp86(M)-r.temp(M)),'hotFrames',nnz(z),'hotRmsPPM',rms0([A(z);B(z)]),...
    'hotDiffRmsPPM',rms0((A(z)-B(z))/2),'hotMaxPPM',max([NaN;abs(A(z));abs(B(z))],[],'omitnan'),...
    'strict',double(all(valid(I)) && ~any(m.delayAlarm(I))),...
    'afterLock',double(any(post) && all(valid(post)) && ~any(m.delayAlarm(post)))); %#ok<AGROW>
  end
 end
end
arrays={traces,pairs,bounds,events,ramps};names={'traces','pairs','bounds','events','ramps'};
for k=1:numel(names)
 a=arrays{k};
 if ~isempty(a),writetable(struct2table([a{:}]),fullfile(dest,['pipe95_' names{k} '.csv']));end
end
end
function [r,m,o,p,b,chip,dm]=get(cache,name,project)
x=load(fullfile(cache,[name '.mat']));r=x.r;m=x.mp;p=x.p;b=x.b;chip=x.chip;dm=x.dm;
o=replay94(r,p,b,project,"clean");
end
function k=first(x)
k=find(x,1);if isempty(k),k=NaN;end
end
function v=ols(a,t,I)
w=t(I);w=w-mean(w);v=1e6*(w'*a(I))/(w'*w);
end
function y=rms0(x)
y=sqrt(mean(x.^2));
end
function [A,B]=pole(r,m,b,p)
d=600e-6*((b.id==7||b.id==9)-(b.id==8))*(r.t>=.65)-.0012*(b.id==7)*(r.t>=1.7);
A=1e6*(m.fitA./(p.pa*(1+d))-1);B=1e6*(m.fitB./(p.pb*(1-d))-1);
end
