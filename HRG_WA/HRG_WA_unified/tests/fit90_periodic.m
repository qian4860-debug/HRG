function fits=fit90_periodic(cache,dest,modes)
% 第90号三模式全周周期正交物理零偏(19项) + 2phi角度纹波(4项)联合最小二乘标定 (严格分离训练与盲留出)。
% 训练集（全周偶角 E0=1 + 全温全Q + 双向速度对，绝不接触奇角 {5.625..84.375}、留出温点、连续斜坡、100 mHz 频差）：
%   1..8  : 25 C, Q=30k, E0=1 全周 8 偶角 [0, 11.25, 22.5, 33.75, 45, 56.25, 67.5, 78.75] deg (omega=0)
%   9..16 : 全温全Q 网格 T in {-40, 0, 60, 85} x Q in {24k, 30k}, 均匀分布全周偶角 (omega=0)
%  17..22 : 3 对共种子双向速度对 (±24 urad/s) 覆盖 25 C / -40 C / +85 C 与全周角
% 联合求解 19 项有界周期速率偏置 + 4 项 2phi 直接角度纹波 + 1 项标度，彻底分离 Mode 3 2phi 参数进动率波与高频镜像角度纹波。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1 || isempty(cache),cache=fullfile(tempdir,'WA90_train');end
if nargin<2 || isempty(dest),dest=fullfile(root,'tests','fit90.json');end
if nargin<3,modes=1:3;end
if ~isfolder(cache),mkdir(cache);end

phiNull=[6.4776e-3, 4.2660e-3, 4.4184e-3];
mNames={'WA90_Continuous_Joint','WA90_NonMux_Joint','WA90_TDM_Mux_Joint'};
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');

spec=[ ...
    25 30000  0.00   0 101; ...
    25 30000 11.25   0 102; ...
    25 30000 22.50   0 103; ...
    25 30000 33.75   0 104; ...
    25 30000 45.00   0 105; ...
    25 30000 56.25   0 106; ...
    25 30000 67.50   0 107; ...
    25 30000 78.75   0 108; ...
   -40 30000 22.50   0 109; ...
     0 30000 45.00   0 110; ...
    60 30000 67.50   0 111; ...
    85 30000  0.00   0 112; ...
   -40 24000 45.00   0 113; ...
    25 24000 67.50   0 114; ...
    85 24000 22.50   0 115; ...
    25 24000 33.75   0 116; ...
    25 30000 22.50 -24 201; ...
    25 30000 22.50 +24 201; ...
   -40 24000 45.00 -24 202; ...
   -40 24000 45.00 +24 202; ...
    85 24000 67.50 -24 203; ...
    85 24000 67.50 +24 203];

tdir=fullfile(tempdir,sprintf('wa90_cache_m%d',modes(1)));if ~isfolder(tdir),mkdir(tdir);end
Simulink.fileGenControl('set','CacheFolder',tdir,'CodeGenFolder',tdir);

for mode=modes
    m=mNames{mode};
    need=[];
    for id=1:size(spec,1)
        fn=sprintf('T90_m%d_%02d.mat',mode,id);
        if id<=8,fn=sprintf('T90_3s_m%d_%02d.mat',mode,id);end
        if ~isfile(fullfile(cache,fn)),need(end+1)=id;end %#ok<AGROW>
    end
    if ~isempty(need)
        assert(~bdIsLoaded(m),'请先关闭 %s',m);
        load_system(fullfile(root,'final',[m '.slx']));cl=onCleanup(@()close_system(m,0));
        for id=need
            tic;
            p=params87(0,mode);
            % 25 C 全周 8 角跑满 3.0 s (5100 帧 > 1.1 个完整 2phi 周期，令 v 与 v*cos(phi2)/v*sin(phi2) 严格正交！)
            if id<=8,p.frames=5100;else,p.frames=2550;end
            p.E0=1;p.tempC=spec(id,1);p.Q=spec(id,2);p.betaDeg=spec(id,3);
            p.omega=spec(id,4)*1e-6;p.seedOffset=spec(id,5);
            p.skewA=0;p.skewB=0;p.fixA=0;p.fixB=0;p.align=0;p.predict=0;
            p.alphaA=1;p.alphaB=1;p.betaA=0;p.betaB=0;p.repole=0;p.txA=1;p.txB=1;
            p.phiTrim=phiNull(mode);p.dynEq=0;p.tSlope=-0.17;
            in=input90(m,p,mode);
            y=sim(in);assert(y.yout.numElements==numel(keys));
            r=struct();for j=1:numel(keys),r.(keys{j})=double(y.yout.getElement(j).Values.Data(:));end
            r.t=(0:p.frames)'/1700;
            fn=sprintf('T90_m%d_%02d.mat',mode,id);
            if id<=8,fn=sprintf('T90_3s_m%d_%02d.mat',mode,id);end
            save(fullfile(cache,fn),'p','r','mode','id');
            fprintf('Train90 m%d id=%02d (T=%+3d Q=%d b=%5.2f w=%+3d N=%d) %.2fs\n',mode,id,spec(id,1),spec(id,2),spec(id,3),spec(id,4),p.frames,toc);
        end
        clear cl
    end
end

% Step 2: 联合求解 19 项有界周期速率偏置 + 4 项 2phi 直接角度纹波 + 1 项标度
zeroIds=1:16;pairIds=reshape(17:22,2,[]);
for mode=modes
    nF=19;nR=4;N=nF+nR+2;
    A=zeros(N,N);G=zeros(N,N,3);S=zeros(2,N,3);
    for id=zeroIds
        [H,~,spd]=obs90(cache,mode,id);assert(spd==0);
        A=A+H'*H;
    end
    for j=1:3
        [L,l,neg]=obs90(cache,mode,pairIds(1,j));
        [R1,r1,pos]=obs90(cache,mode,pairIds(2,j));
        assert(pos>0 && pos==-neg);
        even=0.5*(R1+L);odd=0.5*(R1-L);
        G(:,:,j)=2*(even'*even+odd'*odd);
        S(:,:,j)=[0.5*(r1+l);0.5*(r1-l)];
    end
    M=sum(G,3);best=inf;
    for w=[1 4 16]
        for lam=[1e-6 1e-5 1e-4]
            e=zeros(3,2);
            for j=1:3
                a=solveRidge90(w*A+M-G(:,:,j),lam);
                e(j,:)=(S(:,:,j)*[-a;1]/(1+a(end)))';
            end
            loss=sqrt(mean(sum(e.^2,2)));
            if loss<best,best=loss;bestW=w;bestLam=lam;bestE=e;end
        end
    end
    [v,condNo,rnk]=solveRidge90(bestW*A+M,bestLam);
    coeff=v(1:nF);r2phi=v(nF+1:nF+nR);gain=1+v(end);
    assert(gain>0.95 && gain<1.05 && all(isfinite(coeff)) && all(isfinite(r2phi)));

    trainRes=zeros(numel(zeroIds),1);
    trainAngRMS=zeros(numel(zeroIds),1);
    for k=1:numel(zeroIds)
        id=zeroIds(k);
        fn=sprintf('T90_m%d_%02d.mat',mode,id);if id<=8,fn=sprintf('T90_3s_m%d_%02d.mat',mode,id);end
        a=load(fullfile(cache,fn));r=a.r;
        ang=bias90(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK,coeff,gain,r2phi);
        I=r.t>0.8;vv=r.t(I)-mean(r.t(I));
        trainRes(k)=1e6*(vv'*ang(I))/(vv'*vv);
        trainAngRMS(k)=1e6*std(detrend(ang(I)));
    end
    fits(mode)=struct('mode',mode,'phiTrim',phiNull(mode),'zeroIds',zeroIds,'pairIds',pairIds,...
        'coeff',coeff,'gain',gain,'r2phi',r2phi,'weight',bestW,'ridge',bestLam,...
        'pairCV_urad_s',bestE,'cvRMS_urad_s',best,...
        'trainStaticMax_urad_s',max(abs(trainRes)),'trainStaticRMS_urad_s',sqrt(mean(trainRes.^2)),...
        'trainMaxAngRMS_urad',max(trainAngRMS),...
        'designCondition',condNo,'designRank',rnk); %#ok<AGROW>
    fprintf('Fit90 m%d: phiTrim=%.4f mrad gain=%.7f trainMax=%.3f trainRMS=%.3f urad/s maxAngRMS=%.2f urad r2phi=[%.1f %.1f %.1f %.1f] cond=%.3g\n',...
        mode,phiNull(mode)*1e3,gain,max(abs(trainRes)),sqrt(mean(trainRes.^2)),max(trainAngRMS),r2phi(1),r2phi(2),r2phi(3),r2phi(4),condNo);
end
if numel(modes)==3
    f=fopen(dest,'w','n','UTF-8');assert(f>=0);cl=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(fits,'PrettyPrint',true));
end
end

function [H,S,speed]=obs90(cache,mode,id)
fn=sprintf('T90_m%d_%02d.mat',mode,id);if id<=8,fn=sprintf('T90_3s_m%d_%02d.mat',mode,id);end
a=load(fullfile(cache,fn));r=a.r;speed=a.p.omega*1e6;
[z,~,F,R]=bias90(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK);
t=r.t(:);
D=[cumsum(F,1)*1e6/1700, R*1e6, speed*t, z*1e6-speed*t];
I=t>=0.5;H=(D(I,:)-mean(D(I,:),1))/sqrt(nnz(I));
I2=t>0.7;v=t(I2)-mean(t(I2));S=v'*D(I2,:)/(v'*v);
end

function [a,condNo,rnk]=solveRidge90(H,lam)
X=H(1:end-1,1:end-1);y=H(1:end-1,end);
d=sqrt(max(1e-24,diag(X)));
R=X./(d*d');
condNo=sqrt(cond(R));rnk=rank(R);
n=size(R,1);
reg=lam*eye(n);reg(end,end)=0.1*lam;
a=((R+reg)\(y./d))./d;
end
