function [T,P]=score85c(cache,project,dest)
% 联合标定后只读评估。分开统计偶次偏移、奇次增益和补偿链附加的奇次转移。
root=fileparts(fileparts(mfilename('fullpath')));
old=jsondecode(fileread(fullfile(project,'HRG_WA_unified','tests','fit85b.json')));
f=jsondecode(fileread(fullfile(root,'tests','fit85c.json')));
rows=struct([]);pairs=struct([]);
for m=1:3
    ids=[4:12 15:17 20 21 31:34 41:68];
    for i=ids
        a=load(fullfile(cache,sprintf('m%d_%02d.mat',m,i)));r=a.r;p=a.p;
        [o,q]=replay85c(r,project,m,f);
        I=r.t>1;t=r.t(I);v=t-mean(t);rate=@(x)1e6*(v'*x(I))/(v'*v);
        physical=bias85b(r.az,r.s3,r.phi2,r.gain);
        prior=bias85b(r.az,r.s3,r.phi2,r.gain,old(m).coeff);
        w=o.directionPublished(I);truth=sign(p.omega);
        before=replay85c(r,project,m,f,0,false);unprotected=before.directionPublished(I);
        % 仅评分端使用真实环境。窗口在两采样中心之间，按独立共模源的同一时间对齐。
        y=200-170*(r.temp-25-p.tempRate*212.5/1700);
        ix=find(o.boundOK);assert(all(ix>425));
        d=@(x)x(ix)-x(ix-425);
        under=abs(d(o.common)-d(y))-o.U86(ix);
        dw=abs(d(o.witness86)-d(y));
        jt=I & o.thermalOK==1;
        rec=struct('mode',m,'id',i,'beta',p.betaDeg,'temp',p.tempC,'Q',p.Q,...
            'omega',1e6*p.omega,'physical',rate(physical),'prior',rate(prior),...
            'jointBias',rate(o.corrAng)*f(m).gain,'joint',rate(o.corrAng),...
            'ungatedFalse',nnz(unprotected~=0 & truth==0),'ungatedPublished',nnz(before.angleValid(I)),...
            'published',nnz(o.angleValid(I)),'correct',nnz(w==truth & truth~=0),...
            'wrong',nnz(w*truth<0),'false',nnz(w~=0 & truth==0),...
            'eligible',nnz(jt),'thermalWorst',max([0;abs(o.temp86(jt)-r.temp(jt))]),...
            'qWorst_pct',100*max([0;abs(o.q86(jt)/p.Q-1)]),'alarm',nnz(q.reason),...
            'usable',numel(ix),'maxU',max([-1;o.U86(ix)]),'minU',min([inf;o.U86(ix)]),...
            'witnessDelta',max([0;dw]),'outside',nnz(dw>1.3+1e-9),'under',nnz(under>1e-9));
        if isempty(ix),rec.minU=-1;end
        if isempty(rows),rows=rec;else,rows(end+1)=rec;end %#ok<AGROW>
    end
end
T=struct2table(rows);
for m=1:3
    for i=[10 15 31 41:2:61]
        j=i+1+(i<41);
        a=T(T.mode==m & T.id==i,:);b=T(T.mode==m & T.id==j,:);
        assert(a.omega<0 && b.omega==-a.omega);
        diffPct=@(n)100*((b.(n)-a.(n))/(2*b.omega)-1);
        rec=struct('mode',m,'minus',i,'plus',j,'training',double(i>=41 && i<=56),...
            'beta',a.beta,'speed',b.omega,'physical_pct',diffPct('physical'),...
            'prior_pct',diffPct('prior'),'jointBias_pct',diffPct('jointBias'),'joint_pct',diffPct('joint'),...
            'biasLeak_pp',diffPct('jointBias')-diffPct('physical'),...
            'evenPrior',(a.prior+b.prior)/2,'evenJoint',(a.joint+b.joint)/2,...
            'correct',a.correct+b.correct,'wrong',a.wrong+b.wrong);
        if isempty(pairs),pairs=rec;else,pairs(end+1)=rec;end %#ok<AGROW>
    end
end
P=struct2table(pairs);
if ~isempty(dest)
    writetable(T,fullfile(dest,'cases85c.csv'));writetable(P,fullfile(dest,'pairs85c.csv'));
end
disp(P(P.training==0,{'mode','minus','prior_pct','joint_pct','biasLeak_pp','evenJoint','correct','wrong'}));
disp(T(T.id>=63,{'mode','id','eligible','thermalWorst','qWorst_pct','published','false','usable'}));
end
