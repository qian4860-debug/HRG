function fits=fit85d_tq(cache,dest,modes)
% 第85D号全温(-40..+85 C)全Q(24k..30k)三模式独立联合标定。
% 仅使用隔离载波 WA85D_{Continuous,TDM_NonMux,TDM_Mux}.slx 在训练集(id 1..20)的在线可观量，
% 绝不接触盲留出集(id 21..40)与真值温度/Q。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1 || isempty(cache),cache=fullfile(tempdir,'WA85D_train');end
if nargin<2 || isempty(dest),dest=fullfile(root,'tests','fit85d.json');end
if nargin<3,modes=1:3;end
if ~isfolder(cache),mkdir(cache);end

names={'WA85D_Continuous','WA85D_TDM_NonMux','WA85D_TDM_Mux'};
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');
src={'ThermalX','ThermalY','NoiseX','NoiseY'};

% Step 1: 采集训练集(1..20)缓存（已存在则复用）
for mode=modes
    m=names{mode};
    need=[];
    for id=1:20
        if ~isfile(fullfile(cache,sprintf('T85D_m%d_%02d.mat',mode,id))),need(end+1)=id;end %#ok<AGROW>
    end
    if ~isempty(need)
        assert(~bdIsLoaded(m),'请先关闭 %s',m);
        load_system(fullfile(root,'final',[m '.slx']));c=onCleanup(@()close_system(m,0));
        for id=need
            tic;[p,seed]=case85d(id);
            if mode==1,p.prl=0.50;else,p.prl=0.25;end
            in=input85(m,p,mode);in=in.setModelParameter('SimulationMode','accelerator');
            for j=1:4,in=in.setBlockParameter([m '/Condition/Source' src{j}],'Seed',num2str(seed+j));end
            y=sim(in);assert(y.yout.numElements==numel(keys));
            r=struct();
            for j=1:numel(keys)
                r.(keys{j})=double(y.yout.getElement(j).Values.Data(:));
            end
            r.t=(0:p.frames)'/1700;
            save(fullfile(cache,sprintf('T85D_m%d_%02d.mat',mode,id)),'p','r','mode','id','seed');
            fprintf('Train85D m%d id=%02d (T=%.0f Q=%d w=%.0f) %.2fs\n',mode,id,p.tempC,p.Q,p.omega*1e6,toc);
        end
        clear c
    end
end

% Step 2: 15项在线可观全温全Q零偏 + 联合标度拟合（含留一对交叉验证选正则）
zeroIds=1:12;pairIds=reshape(13:20,2,[]);
for mode=modes
    nF=15;N=nF+2; % 15 coeff + scale_dev + rhs
    A=zeros(N,N);G=zeros(N,N,4);S=zeros(2,N,4);
    for id=zeroIds
        [H,~,spd]=obs85d(cache,mode,id);assert(spd==0);
        A=A+H'*H;
    end
    for j=1:4
        [L,l,neg]=obs85d(cache,mode,pairIds(1,j));
        [R,r,pos]=obs85d(cache,mode,pairIds(2,j));
        assert(pos>0 && pos==-neg);
        even=0.5*(R+L);odd=0.5*(R-L);
        G(:,:,j)=2*(even'*even+odd'*odd);
        S(:,:,j)=[0.5*(r+l);0.5*(r-l)];
    end
    M=sum(G,3);best=inf;
    for w=[1 4 16]
        for lam=[1e-6 1e-4 1e-3 1e-2 0.05]
            e=zeros(4,2);
            for j=1:4
                a=solveRidge(w*A+M-G(:,:,j),lam);
                e(j,:)=(S(:,:,j)*[-a;1]/(1+a(end)))';
            end
            loss=sqrt(mean(sum(e.^2,2)));
            if loss<best
                best=loss;bestW=w;bestLam=lam;bestE=e;
            end
        end
    end
    [v,condNo,rnk]=solveRidge(bestW*A+M,bestLam);
    coeff=v(1:nF);gain=1+v(end);
    assert(gain>0.95 && gain<1.05 && all(isfinite(coeff)),'标度或系数异常');
    % 评估训练集静止残余斜率
    trainRes=zeros(numel(zeroIds),1);
    for k=1:numel(zeroIds)
        a=load(fullfile(cache,sprintf('T85D_m%d_%02d.mat',mode,zeroIds(k))));r=a.r;
        ang=bias85d(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK,coeff,gain);
        I=r.t>1;vv=r.t(I)-mean(r.t(I));
        trainRes(k)=1e6*(vv'*ang(I))/(vv'*vv);
    end
    fits(mode)=struct('mode',mode,'zeroIds',zeroIds,'pairIds',pairIds,...
        'coeff',coeff,'gain',gain,'weight',bestW,'ridge',bestLam,...
        'pairCV_urad_s',bestE,'cvRMS_urad_s',best,...
        'trainStaticMax_urad_s',max(abs(trainRes)),'trainStaticRMS_urad_s',sqrt(mean(trainRes.^2)),...
        'designCondition',condNo,'designRank',rnk); %#ok<AGROW>
    fprintf('Fit85D m%d: gain=%.8f w=%d lam=%g CV=%.4f trainMax=%.3f trainRMS=%.3f urad/s cond=%.3g\n',...
        mode,gain,bestW,bestLam,best,max(abs(trainRes)),sqrt(mean(trainRes.^2)),condNo);
end
f=fopen(dest,'w','n','UTF-8');assert(f>=0);cl=onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(fits,'PrettyPrint',true));
end

function [H,S,speed]=obs85d(cache,mode,id)
a=load(fullfile(cache,sprintf('T85D_m%d_%02d.mat',mode,id)));r=a.r;speed=a.p.omega*1e6;
[z,~,F]=bias85d(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK);
t=r.t;
D=[cumsum(F,1)*1e6/1700, speed*t, z*1e6-speed*t];
% 仅使用热观测稳定后的段 (t >= 0.7 s) 拟合，避免起振瞬态污染全温全Q回归
I=t>=0.7;H=(D(I,:)-mean(D(I,:),1))/sqrt(nnz(I));
I2=t>1.0;v=t(I2)-mean(t(I2));S=v'*D(I2,:)/(v'*v);
end

function [a,condNo,rnk]=solveRidge(H,lam)
X=H(1:end-1,1:end-1);y=H(1:end-1,end);
d=sqrt(max(1e-24,diag(X)));
R=X./(d*d');
condNo=sqrt(cond(R));rnk=rank(R);
n=size(R,1);
% 对偏置特征施加轻微岭正则，对标度项施加更小正则避免收缩标度
reg=lam*eye(n);reg(end,end)=0.1*lam;
a=((R+reg)\(y./d))./d;
end
