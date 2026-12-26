function [N,P]=score91(cache,project,dest,complete,trimmed)
% 相同轨迹、相同时间窗，比对候选角斜率和经资格门实际发布的方向。
if nargin<2,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<3,dest=fileparts(mfilename('fullpath'));end
if nargin<4,complete=true;end
if nargin<5,trimmed=false;end
if ~isfolder(dest),mkdir(dest);end
base=fullfile(project,'HRG_WA_unified','tests');
fit=jsondecode(fileread(fullfile(base,'fit90.json')));
oldFit=jsondecode(fileread(fullfile(base,'fit85d.json')));
rows={};pairs={};same={};
runs=[0 200 256 800];if trimmed,runs=[200 256];end
for n=runs
    F=fit;if trimmed,F=apply91(fit,n);end
    ids=1:35;if n==0,ids=1:4;elseif n==800,ids=[1:4 35];end
    for id=ids
        if ~complete
            if n==800,continue;end
            if n==200 && ~ismember(id,[1:4 12:13 16:23 28:29]),continue;end
            if n==256 && ~ismember(id,[1:15 34 35]),continue;end
        end
        for j=-1:1
            x=trace91(cache,n,id,j);r=x.r;p=x.p;ok=1;
            if n==0
                label="archive"+id;
                a=replay85d(r,project,2,oldFit);
                b=replay90(r,project,2,fit,0);
                o=b;if id==4,o=a;end
                r.predC=r.temp86;r.active=zeros(size(r.t));
            else
                label=x.label;ok=support91(id);
                o=replay91(r,project,F,p,ok);
            end
            early=r.t>1 & r.t<=2;
            I=r.t>1.2 & r.t<=2.2;if n==0 && id==4,I=early;end
            assert(nnz(I)==1700 && nnz(early)==1700);
            sl=@(ang,ix)ols91(ang,ix,r.t);
            truth=atan2(2*(r.x.*r.y+r.vx.*r.vy),r.x.^2+r.vx.^2-r.y.^2-r.vy.^2);
            da=angle(exp(1i*(r.az-truth)))*2.5e5;
            d=o.direction(I);de=o.direction(early);net=r.predC-r.temp;rawT=r.temp86-r.temp;
            if n==0
                same{end+1}=struct('track',id,'omega',j*10,'early85d',sl(a.angle_corr,early),...
                    'early90',sl(b.angle_corr,early),'main85d',sl(a.angle_corr,I),...
                    'main90',sl(b.angle_corr,I),'tEnd',r.t(end)); %#ok<AGROW>
            end
            rows{end+1}=struct('n',n,'id',id,'label',label,'beta',p.betaDeg,'omega',10*j,...
                'T0',p.tempC,'ramp',p.tempRate,'qualified',ok,'seed',p.seedOffset,...
                'early',sl(o.angle_corr,early),'rate',sl(o.angle_corr,I),...
                'raw',sl(-unwrap(r.az)/(4*p.B),I),'mech',sl(-unwrap(truth)/(4*p.B),I),...
                'stdAngle',1e6*std(detrend(o.angle_corr(I))),'stdRead',std(da(I)),...
                'meanTerror',mean(rawT(I)),'predError',mean(net(I)),'rmsPred',sqrt(mean(net(I).^2)),...
                'active',nnz(r.active(I)),'thermal',nnz(r.thermalOK(I)),'domain',nnz(o.domain(I)),...
                'earlyGood',nnz(de==j & j~=0),'earlyFalse',nnz(de~=0 & j==0),...
                'earlyReverse',nnz(de*j<0),'earlyValid',nnz(o.angleValid(early)),...
                'valid',nnz(o.angleValid(I)),'falseStatic',nnz(d~=0 & j==0),'reverse',nnz(d*j<0),...
                'good',nnz(d==j & j~=0),'clips',sum(r.clips),'std80',std(o.rate80(I))*1000,...
                'minAbs480',min(abs(o.rate480(I)))*1000); %#ok<AGROW>
        end
        z=struct2table([rows{end-2:end}]);sc=@(v)(v(3)-v(1))/20;
        gate=ok && abs(z.rate(2))<=2 && abs(sc(z.rate)-1)<=.02 && sum(z.good)==3400 && ...
            sum(z.falseStatic+z.reverse+z.clips)==0 && sum(z.valid)==5100;
        pairs{end+1}=struct('n',n,'id',id,'label',label,'beta',p.betaDeg,'qualified',ok,...
            'earlyZero',z.early(2),'earlyScale',sc(z.early),'earlyGood',sum(z.earlyGood),...
            'earlyFalse',sum(z.earlyFalse),'earlyReverse',sum(z.earlyReverse),'earlyValid',sum(z.earlyValid),...
            'zero',z.rate(2),'scale',sc(z.rate),'stdAngle',z.stdAngle(2),'mech',z.mech(2),...
            'meanTerror',z.meanTerror(2),'predError',z.predError(2),'rmsPred',z.rmsPred(2),...
            'valid',sum(z.valid),'falseStatic',sum(z.falseStatic),'reverse',sum(z.reverse),...
            'good',sum(z.good),'clips',sum(z.clips),'pass',double(gate)); %#ok<AGROW>
    end
    fprintf('scored n%d\n',n);
end
N=struct2table([rows{:}]);P=struct2table([pairs{:}]);
if trimmed
    writetable(N,fullfile(dest,'corrected91.csv'));writetable(P,fullfile(dest,'transfer91.csv'));return
end
writetable(N,fullfile(dest,'traces91.csv'));writetable(P,fullfile(dest,'pairs91.csv'));
writetable(struct2table([same{:}]),fullfile(dest,'sameTrack91.csv'));
J=readtable(fullfile(base,'pairs90_joint.csv'),'TextType','string');
Th=readtable(fullfile(base,'thermal90_ramps.csv'),'TextType','string');
B=readtable(fullfile(base,'pairs89.csv'),'TextType','string');
test=[J.zero(J.label=="M2_elec_b45");J.zero(J.label=="M2_blind_b39.375");...
    Th.zero(Th.label=="ramp_heat_m30_p20Cs_dyn1");B.zero(B.id==30)];
U=P(P.n==0,:);assert(numel(test)==4);
A=table(U.id,test,U.zero,U.zero-test,'VariableNames',{'track','archive','replayed','delta'});
writetable(A,fullfile(dest,'audit90_native91.csv'));
end

function v=ols91(x,I,t)
a=t(I);a=a-mean(a);v=1e6*(a'*x(I))/(a'*a);
end
