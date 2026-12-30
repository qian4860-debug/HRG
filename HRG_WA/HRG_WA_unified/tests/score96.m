function score96(cache,dest,subset)
% 重读 76 口快照。评分阶段才使用真值，不向估计或撤销逻辑馈入真值。
P=plan96(true);
if nargin<3,subset="ABHCDEX";end
P=P(ismember(P.stage,string(cellstr(char(subset)'))),:);
cases={};ev={};edges={};ticks={};pairs={};ramp={};controls={};poles={};
N=height(P);
for k=-1:N
    if k<=0
        Q=30000+(-1-k)*6000;name="old_"+Q;
        label="A";arm=0;cal=0;j=0;
    else
        name=P.name(k);arm=P.arm(k);label=P.stage(k);cal=P.cal(k);j=P.j(k);
    end
    x=load(fullfile(cache,name+".mat"));
    if k>0,assert(isequaln(P(k,:),x.row));end
    r=x.r;mp=x.mp;b=x.b;p=x.p;
    t=r.t;z=gates96(x);assert(~any(z.diff),'Thermal mismatch');
    [d,v]=publish96(x.rate80,x.motion);assert(all(v<=x.motionValid));
    [dr,val]=fixed95_direction(x.rate80,x.rate480,x.ready,x.angleValid,x.blank);
    [y,q]=control95_kernel([],p,[r.ix r.iy r.qx r.qy]);
    err=y(:,5:9)-[r.E r.s3 r.az r.phi2 r.lead];
    controls{end+1}=struct('source',name,'frames',numel(t),'directionDiff',nnz(dr~=x.motion|val~=x.motionValid),...
        'feedbackWordDiff',nnz(err),'maxFeedbackError',max(abs(err),[],'all'),'peak',q.peak,'saturations',q.satCount,'thermalDiff',nnz(z.diff));
    s=600e-6*(b.id==7||b.id==9)*(t>=.65)-.0012*(b.id==7)*(t>=1.7);
    eA=1e6*(mp.fitA./(p.pa*(1+s))-1);eB=1e6*(mp.fitB./(p.pb*(1-s))-1);
    a=x.angleValid>0;idx=first(a);post=(1:numel(t))'>=idx;
    if label=="A"
        jumps=find(diff(z.thermal)~=0)+1;
        for i=jumps(:)'
            edges{end+1}=struct('Q',p.Q,'arm',arm,'frame',i-1,'on',z.thermal(i),'q',z.q(i),...
                'temp',z.temp(i),'fc',z.fc(i),'fc2',z.fc(min(i+2,height(z))),'apStep',z.ap(i)-z.ap(i-1),...
                'badQ',double(z.badQ(i)),'badBand2',double(z.badBand(min(i+2,height(z)))));
        end
        for n=1:6
            I=t>n-1 & t<=n;assert(nnz(I)==1700);
            ticks{end+1}=struct('Q',p.Q,'arm',arm,'second',n,'badAmp',nnz(z.badAmp(I)),'badBand',nnz(z.badBand(I)),...
                'badQ',nnz(z.badQ(I)),'qGate340Missing',nnz(z.run(I)<340),'badT',nnz(z.badT(I)),'badS3',nnz(z.badS3(I)),...
                'thermal',nnz(z.thermal(I)),'pilot',nnz(z.pilot(I)),'valid',nnz(a(I)),...
                'fls',nnz(x.motion(I)),'vetoFls',nnz(d(I)),'maxQ',max(z.q(I)),'minQ',min(z.q(I)),...
                'alarms',nnz(mp.delayAlarm(I)),'maxStep',max(abs(diff(r.ap86(I)))));
        end
    end
    if label=="C"
        I=find(t>=1.7 & t<=2.2);L=I(end-169:end);
        e=max(abs([eA eB]),[],2);bad=e(I)>=50 | mp.pilotValid(I)==0;
        last=max([0;find(bad)]);
        poles{end+1}=struct('unit',b.unit,'g',b.id,'omega',j*10,'samples',numel(I),...
            'firstErrorPPM',e(I(1)),'bad',nnz(bad),'lastBad_ms',last/1.7,'censored',double(bad(end)),...
            'maxLast100PPM',max(e(L)),'pilotLast100',nnz(mp.pilotValid(L)),'validLast100',nnz(a(L)));
    end
    if label=="D"
        I=t>0;J=r.temp>=84 & mp.pilotValid>0;
        ramp{end+1}=struct('Q',p.Q,'slope',p.tempRate,'T0',p.tempC,'Tend',r.temp(end),'frames',nnz(I),...
            'valid',nnz(a(I)),'first_s',(idx-1)/1700,'lostAfterLock',nnz(post & ~a),'epochs',max(x.epoch),...
            'fls',nnz(x.motion(I)),'vetoFls',nnz(d(I)),'alarm',nnz(mp.delayAlarm(I)),...
            'hot',nnz(J),'hotMax',max([NaN;abs(eA(J));abs(eB(J))],[],'omitnan'),'clips',sum(r.clips));
    end
    if label=="E"
        points=round(1700*[2.2 3.8 5.4 7 8.6]);target=[-1 0 -1 1];
        for n=1:4
            I=points(n)+1:points(n+1);
            for rule=0:1
                b0=x.motion(I);if rule==1,b0=d(I);end
                right=b0==target(n);late=right & a(I);
                hit=first(right);locked=first(movsum(double(right),[84 0])==85);
                last=max([0;find(~right)]);
                ev{end+1}=struct('unit',b.unit,'g',b.id,'event',n,'rule',rule,'target',target(n),...
                    'first_ms',(hit-1)/1.7,'stable50_ms',(locked-85)/1.7,'settle_ms',last/1.7,...
                    'lateValidOK',nnz(late(end-1699:end)),'wrong',nnz(b0*target(n)<0),...
                    'falseStop',nnz(target(n)==0 & b0~=0),'missing',nnz(target(n)~=0 & b0==0),...
                    'valid',nnz(a(I)),'rateLate',ols(x.angle_corr,t,I(end-1699:end)));
            end
        end
    end
    if ismember(label,["H" "A" "X"]),I=t>5 & t<=6;else,I=t>1.2 & t<=2.2;end
    assert(nnz(I)==1700);prior=x.motion(I);alt=d(I);rate=NaN;
    if all(a(I)),rate=ols(x.angle_corr,t,I);end
    cases{end+1}=struct('source',name,'stage',label,'Q',p.Q,'arm',arm,'cal',cal,'unit',b.unit,'g',b.id,'omega',j*10,...
        'frames',p.frames,'thermalTransitions',nnz(diff(z.thermal)),'first_s',(idx-1)/1700,'gaps',nnz(post & ~a),...
        'rate',rate,'valid',nnz(a(I)),'epoch',max(x.epoch),'thermal',nnz(r.thermalOK(I)),...
        'pilot',nnz(mp.pilotValid(I)),'alarm',nnz(mp.delayAlarm(I)),'clips',sum(r.clips),...
        'good',nnz(prior==j&j~=0),'rev',nnz(prior*j<0),'fls',nnz(prior~=0 & j==0),...
        'vetoGood',nnz(alt==j&j~=0),'vetoRev',nnz(alt*j<0),'vetoFls',nnz(alt~=0 & j==0),...
        'poleRMS',sqrt(mean([eA(I);eB(I)].^2)),'diffRMS',sqrt(mean(((eA(I)-eB(I))/2).^2)),...
        'maxPolePPM',max(abs([eA(I);eB(I)])),'maxPreEdgePPM',max(abs([eA(I&t<1.65);eB(I&t<1.65);NaN]),[],'omitnan'));
    if ismember(label,["H" "B" "C" "X"]) && j==1
        U=struct2table([cases{end-2:end}]);assert(isequal(U.omega,[-10;0;10])&&numel(unique(U.stage))==1);
        zero=U.rate(2);scale=5*(U.rate(3)-U.rate(1))-100;
        stable=abs(zero)<=2&&abs(scale)<=2&&sum(U.valid)==5100&&max(U.epoch)==1&&~any(U.clips+U.alarm);
        strict=stable && sum(U.good)==3400&&~any(U.fls+U.rev);
        after=stable && sum(U.vetoGood)==3400&&~any(U.vetoRev+U.vetoFls);
        pairs{end+1}=struct('stage',label,'Q',p.Q,'cal',cal,'unit',b.unit,'g',b.id,'zero',zero,'scalePct',scale,...
            'valid',sum(U.valid),'good',sum(U.good),'rev',sum(U.rev),'fls',sum(U.fls),...
            'vetoGood',sum(U.vetoGood),'vetoRev',sum(U.vetoRev),'vetoFls',sum(U.vetoFls),...
            'poleRMS',sqrt(mean(U.poleRMS.^2)),'diffRMS',sqrt(mean(U.diffRMS.^2)),...
            'pilot',sum(U.pilot),'maxPolePPM',max(U.maxPolePPM),'maxPreEdgePPM',max(U.maxPreEdgePPM),...
            'epoch',max(U.epoch),'alarm',sum(U.alarm),'clips',sum(U.clips),'strict',double(strict),'vetoStrict',double(after));
    end
end
parts={cases,ev,edges,ticks,pairs,ramp,controls,poles};files={'cases','events','edges','thermal','pairs','ramps','control','poles'};
for k=1:numel(parts)
    a=parts{k};if isempty(a),continue,end
    writetable(struct2table([a{:}]),fullfile(dest,[files{k} '96.csv']));
end
end
function v=ols(a,t,I)
% 消除大角度常值造成的抵消误差。含截距的最小二乘斜率不变。
w=t(I);w=w-mean(w);z=a(I);v=1e6*(w'*(z-z(1)))/(w'*w);
end
function k=first(a)
k=find(a,1);if isempty(k),k=NaN;end
end
