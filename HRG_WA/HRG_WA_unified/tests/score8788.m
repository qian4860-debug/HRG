function [T,N,H,P]=score8788(cache,project,dest,arches,ids)
% 三种评分分开。载波相对机械端的角差，原85D读出标度，以及旧导航门的实际发布率。
if nargin<2,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<3,dest=fileparts(mfilename('fullpath'));end
if nargin<4,arches=1:8;end
if nargin<5,ids=[-3:14 20:65 70:84 90:95 100:105 110:115 120:128];end
if ~isfolder(dest),mkdir(dest);end
fit=jsondecode(fileread(fullfile(project,'HRG_WA_unified','tests','fit85d.json')));
allCases={};nav={};harm={};pairs={};
for j=arches
    runIDs=intersect(ids,ids8788(j));
    for id=runIDs
        x=trace8788(cache,j,id);r=x.r;p=x.p;
        n=p.frames+1;I=n-31:n;
        S=2*(r.x.*r.y+r.vx.*r.vy);R=r.x.^2+r.vx.^2-r.y.^2-r.vy.^2;
        truth=atan2(S,R);
        % 同一帧末比较，不倒移以补偿算法延迟。评分的机械量未进入解调。
        da=r.az-truth;e=atan2(sin(da),cos(da))*2.5e5;
        allCases{end+1}=struct('arch',j,'id',id,'code',x.code,'frames',p.frames,...
            'beta',p.betaDeg,'temp',p.tempC,'omega',p.omega*1e6,'role',p.role,'swap',p.cross,...
            'equal',p.equal,'pC',p.qinj*1e12,'RonX',p.ron(1),'RonY',p.ron(2),...
            'bias_urad',mean(e(I)),'std_urad',std(e(I),1),'peak_urad',max(abs(e(I))),...
            'E',mean(r.E(I)),'s3',mean(r.s3(I)),'clips',sum(r.clips),...
            'thermalOK',nnz(r.thermalOK(I))); %#ok<AGROW>
        if p.frames~=3400,continue;end
        I=r.t>1;t=r.t(I);t=t-mean(t);
        slope=@(a)1e6*(t'*a(I))/(t'*t);
        o=replay85d(r,project,x.mode,fit);
        d=o.direction(I);sgn=sign(p.omega);
        nav{end+1}=struct('arch',j,'id',id,'code',x.code,'omega',p.omega*1e6,...
            'raw',slope(-unwrap(r.az)/(4*p.B)),'mechanical',slope(-unwrap(truth)/(4*p.B)),...
            'corrected',slope(o.angle_corr),'valid',nnz(o.angleValid(I)),...
            'direction',nnz(d),'good',nnz(d==sgn & sgn~=0),'reverse',nnz(d*sgn<0),...
            'falseStatic',nnz(d~=0 & sgn==0),'domain',nnz(o.domain(I)),...
            'clips',sum(r.clips),'thermalOK',nnz(r.thermalOK(I))); %#ok<AGROW>
    end
end
T=struct2table([allCases{:}]);N=table();if ~isempty(nav),N=struct2table([nav{:}]);end
for j=arches
    for code=[0 1 5 6 10 8 15]
        if isempty(nav),continue;end
        z=N(N.arch==j & N.code==code,:);
        if height(z)~=3,continue;end
        z=sortrows(z,'omega');assert(isequal(z.omega,[-10;0;10]));
        sc=@(v)(v(3)-v(1))/20;
        pairs{end+1}=struct('arch',j,'code',code,'zero',z.corrected(2),...
            'rawScale',sc(z.raw),'mechScale',sc(z.mechanical),'scale',sc(z.corrected),...
            'scalePass',abs(sc(z.corrected)-1)<=.02,'false',sum(z.falseStatic),...
            'reverse',sum(z.reverse),'good',sum(z.good),'angleFrames',sum(z.valid),...
            'clips',sum(z.clips)); %#ok<AGROW>
    end
    % 0..78.75° 等间隔8角，拟合常数与4、8次谐波。另报最大角差与残差，避免把滤波纹波当成偏置。
    for code=[1 5 6 7 8]
        z=T(T.arch==j & T.code==code & T.id>=20 & T.id<60,:);
        if height(z)~=8,continue;end
        t=4*deg2rad(z.beta);A=[ones(8,1) sin(t) cos(t) sin(2*t) cos(2*t)];
        y=z.bias_urad;b=A\y;
        harm{end+1}=struct('arch',j,'code',code,'DC',b(1),'H4',norm(b(2:3)),...
            'H8',norm(b(4:5)),'residual',max(abs(y-A*b)),'maxMean',max(abs(y)),...
            'peak',max(z.peak_urad),'maxStd',max(z.std_urad),'clips',sum(z.clips)); %#ok<AGROW>
    end
end
H=table();P=table();
if ~isempty(harm),H=struct2table([harm{:}]);end
if ~isempty(pairs),P=struct2table([pairs{:}]);end
writetable(T,fullfile(dest,'cases8788.csv'));
if ~isempty(nav),writetable(N,fullfile(dest,'nav8788.csv'));end
if ~isempty(pairs),writetable(P,fullfile(dest,'pairs8788.csv'));end
if ~isempty(harm),writetable(H,fullfile(dest,'harmonics8788.csv'));end
end
