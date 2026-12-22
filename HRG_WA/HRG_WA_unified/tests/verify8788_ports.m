function s=verify8788_ports(dest)
% #87/88 独立五电极端接对照。需 Parameter 和 Heading 在 MATLAB 路径。
% 离线十态精确 ZOH，端压逐拍延续，角度只用于设置初态、开环激励和评分。
% 无控制器、噪声或热漂移。表头和 C/V 仅是行为模型，电流正向指向检测电阻。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if ~isfolder(dest),mkdir(dest);end
p=carrier85_params();a=afeConvPara();p.omega=0;p.frames=6;
assert(p.fs==a.fs && p.fs/p.f0==800 && a.latency==5 && p.frame==3200);
assert(isequal([a.driveEnd a.bleedEnd a.validStart a.readEnd],[800 1200 2000 2800]));
s.beta_deg=0:5.625:84.375;s.frames=p.frames;s.fs_Hz=p.fs;s.adcDelay_ticks=a.latency;
s.taps={'X+','Y+','X-','Y-'};s.symKernelMaxAbs=checkKernel(p);
assert(s.symKernelMaxAbs<1e-12,'与 plant85_coeffs 的对称核不一致。');
one=ones(4,1);theta=[1.04;.98;.97;1.01];other=theta([3 4 1 2]);
% 驱动链等效耦合偏差只改驱动力，作为反例，不代表压电材料破坏互易。
drive=theta.*[1.02;.98;.98;1.02];s.theta=theta;s.driveStress=drive;
q=runCase(p,a,3,s.beta_deg,one,one,false,'parallel',0);
t=runCase(p,a,3,s.beta_deg,theta,theta,false,'parallel',0);
u=runCase(p,a,3,s.beta_deg,other,other,false,'parallel',0);
% 相同物理端接上，既存逐极电流，也检查同极性接线会丢掉多少信号。
s.nomCommonToDiff=commonRatio(q.taps);
s.mismatchCommonToDiff=commonRatio(t.taps);
s.swapTapRel=relative(t.taps,u.taps);
s.swapDiffRel=relative(t.current,u.current);
assert(s.nomCommonToDiff<1e-10 && s.mismatchCommonToDiff>1e-3);
assert(s.swapTapRel>.01 && s.swapDiffRel<1e-9,'未得到预期的轴内交换反例。');

% 依次比较端口不换向与每帧换向。每列是独立角域轨迹，读出窗只取最后一对帧。
% 比较换向前后复幅的平均值和对称表头的夹角。只作朴素基线，不使用注入真值补偿。
labels={'symmetric','reciprocal','drive_only_stress','antisymmetric','common_axis'};
ths=[one theta theta [1.04;.98;.96;1.02] [1.04;.98;1.04;.98]];
thd=ths;thd(:,3)=drive;
r=runCase(p,a,2,s.beta_deg,one,one,false,'parallel',0);
rr=runCase(p,a,2,s.beta_deg,one,one,true,'parallel',0);
s.roleSymmetricReadRel=relative(r.current,rr.current);
ref=getAngle(mean(r.both,3));roles=cell(1,numel(labels));
for k=1:numel(labels)
    if k==1
        holdCase=r;alt=rr;
    else
        holdCase=runCase(p,a,2,s.beta_deg,thd(:,k),ths(:,k),false,'parallel',0);
        alt=runCase(p,a,2,s.beta_deg,thd(:,k),ths(:,k),true,'parallel',0);
    end
    fixErr=angleErr(getAngle(mean(holdCase.both,3)),ref);
    revErr=angleErr(getAngle(mean(alt.both,3)),ref);
    % 电压钳位、小信号、去掉 Cp 和 Cc 的端口运动导纳。只用于互易性真值评分。
    R=motionReciprocity(p,thd(:,k),ths(:,k));
    roles{k}=struct('condition',labels{k},'maxFixed_urad',max(abs(fixErr)),...
        'maxAlternating_urad',max(abs(revErr)),...
        'peakRoleFirstTick_mV',1e3*alt.maxTransition,...
        'xReciprocityRel',R(1),'yReciprocityRel',R(2),...
        'clipFixed',holdCase.clips,'clipAlternating',alt.clips);
end
roles=[roles{:}];
assert(roles(2).xReciprocityRel<1e-12 && roles(3).xReciprocityRel>.01);
assert(roles(4).maxAlternating_urad<roles(4).maxFixed_urad && roles(5).maxAlternating_urad>1000);
s.roles=roles;
% 未选轴接等效假负载、泄放电阻或保留漏导。0.1 pC 为有符号、差模测试激励。
% 依次打开 X、Y。换向 M2 另列，保证读出、驱动预算和双链基准一致。
methods={'dummy','bleed','float','dummy'};charge=[0 0 0 .1];
rows=cell(1,48);j=0;
for kind=1:3
    mode=2+(kind==3);alternate=kind==2;
    dual=runCase(p,a,mode,s.beta_deg,theta,theta,alternate,'parallel',0);
    matched=runCase(p,a,mode,s.beta_deg,theta,theta,alternate,'dummy',0);
    for k=1:numel(methods)
        if k==1
            single=matched;
        else
            single=runCase(p,a,mode,s.beta_deg,theta,theta,alternate,methods{k},charge(k));
        end
        rawDelta=relative(dual.current,single.current);
        if k==1,assert(rawDelta<1e-12,'假负载改变了表头输入。');end
        for cut=[0 64 200 400]
            j=j+1;
            d=score(dual,single,matched,cut);
            if k==1,assert(d.memoryResidual<1e-12,'单链与同窗双链的差不符合 C/V 一阶零输入响应。');end
            rows{j}=struct('mode',mode,'alternate',double(alternate),'unselected',methods{k},...
                'injection_pC',charge(k),'blank_ticks',cut,'valid_per_axis',800-cut,...
                'currentDeltaRel',rawDelta,'maxSharedVsDual_urad',d.err,...
                'rmsSharedVsDual_urad',d.rms,'maxVsDummy_urad',d.term,...
                'maxCVFitVsDual_urad',d.four,'maxTwoPoleVsDual_urad',d.five,...
                'maxTwoPoleVsDummy_urad',d.loadFit,'memoryResidual_V',d.memoryResidual,...
                'maxDualWindowShift_urad',d.window,'peakCurrent_uA',max(abs(single.current),[],'all')*1e6,...
                'maxAbsCV_V',single.peakV,'clipAll',single.clips,'clipUsed',d.clipUsed);
        end
    end
end
rows=[rows{:}];
s.nRows=numel(rows);s.schedule={'1200:1999 X','2000:2799 Y'};
s.sharedCases=rows;
assert(all(isfinite(cell2mat({rows.maxSharedVsDual_urad}))) && numel(rows)==48);
writetable(struct2table(roles),fullfile(dest,'ports8788_roles.csv'));
writetable(struct2table(rows),fullfile(dest,'ports8788_loads.csv'));
fid=fopen(fullfile(dest,'ports8788.json'),'w','n','UTF-8');assert(fid>0);
done=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(s,'PrettyPrint',true));
fprintf('K=%.3g, common/diff=%.3g, flip taps=%.3g, flip diff=%.3g. %d load tests.\n',...
    s.symKernelMaxAbs,s.nomCommonToDiff,s.swapTapRel,s.swapDiffRel,s.nRows);
end

function r=runCase(p,a,mode,beta,td,ts,alternate,termination,injPC)
% 对 COM 的四个独立端口，顺序 X+ Y+ X- Y-。以下每列独立求解一条物理轨迹。
dual=strcmp(termination,'parallel');N=numel(beta);B=[cosd(2*beta);sind(2*beta)];
state=zeros(10,N);state(1:2,:)=B;F=p.frame;w=2*pi*p.f0;phase=w*p.Ts*((0:F-1)'+.5);
drive=-2*w*p.q0/(p.b*p.driveGain*.25*(1+(mode==3)))*w/(2*p.Q);
u=drive*sin(phase+atan(w*p.tauDrive));u(801:end)=0;
slots=[0 800 1200 2000 2800 3200];kernels=cell(2,5);
for flip=0:double(alternate)
    for m=1:5
        kernels{flip+1,m}=slotKernel(p,mode,m,flip,td,ts,termination);
    end
end
T=F*p.frames;count=1+dual;adcIn=zeros(T,N*count);
r.taps=zeros(3200,4*N);r.current=zeros(3200,N);r.maxTransition=0;
for f=1:p.frames
    for m=1:5
        % 各帧开始时已有上一帧末保护槽的接法，避免虚假二次翻转。
        flip=double(alternate)*mod(f-1+(m==5),2);
        k=kernels{flip+1,m};A=k.A;G=k.G;C=k.C;read=k.read;
        if injPC~=0 && (m==3 || m==4)
            % 单轴读出接通时，每个实际检测端口注入 ±Q，符号随读出极性。
            state(7:10,:)=state(7:10,:)+k.cap\(sign(read(m-2,:))'*injPC*1e-12)/k.vs;
        end
        for n=(slots(m)+1):slots(m+1)
            i=C.*state(7:10,:);v=read*i;
            index=(f-1)*F+n;
            if dual
                adcIn(index,:)=[v(1,:) v(2,:)];
            elseif m==3 || m==4
                adcIn(index,:)=v(m-2,:);
            end
            if f>p.frames-2 && (m==3 || m==4)
                idx=(f-p.frames+1)*1600+n-1200;
                r.taps(idx,:)=[i(1,:) i(2,:) i(3,:) i(4,:)];
                r.current(idx,:)=v(m-2,:);
            end
            state=A*state+G*(u(n)*B);
            if m==5 && n==2801 && alternate
                r.maxTransition=max(r.maxTransition,max(abs(state(7:10,:)),[],'all')*k.vs);
            end
        end
    end
end
% 每列独立一条 C/V 通道，单链在保护槽输入 0，所有样本连续滤波和量化。
pole=exp(-2*pi*a.fcv*p.Ts);cv=filter((1-pole)*a.Rcv,[1 -pole],adcIn,[],1);
r.peakV=max(abs(cv),[],'all');top=2^(a.bitsADC-1);
raw=round(max(-a.rail,min(a.rail,cv))*(2*top/a.spanADC));
codes=max(-top,min(top-1,raw));r.clips=nnz(raw~=codes);
idx=(T-2*F)+(1201:2800)'+[0 F];d=a.latency;
delayed=[zeros(d,N*count);codes(1:end-d,:)];flags=[false(d,N*count);raw(1:end-d,:)~=codes(1:end-d,:)];
r.volts=zeros(1600,N*count,2);r.hit=false(size(r.volts));r.analog=r.volts;
r.poles=[pole exp(-p.Ts/((p.rRead+p.rOn)*p.cp))];
for f=1:2
    r.volts(:,:,f)=delayed(idx(:,f)+d,:)*a.spanADC/(2*top);
    r.hit(:,:,f)=flags(idx(:,f)+d,:);r.analog(:,:,f)=cv(idx(:,f),:);
    if dual,r.both(:,:,f)=estimate(r.volts(:,:,f),1:1600);end
end
end

function k=slotKernel(p,mode,m,flip,td,ts,termination)
% 五段分别为驱动、保护、X 读、Y 读、保护。M2 全时两驱两检，M3 全轴驱检复用。
H=[eye(2);-eye(2)];isReading=(m==3 || m==4);
if mode==2
    d=[1;1;0;0];if flip,d=1-d;end
    r=1-d;b=zeros(4,1);read=H';
else
    d=ones(4,1)*(m==1);r=ones(4,1)*isReading;
    b=ones(4,1)*(m==2 || m==5);read=H'/2;
end
if isReading && (strcmp(termination,'float') || strcmp(termination,'bleed'))
    remove=logical(abs(H(:,5-m)).*r);
    r(remove)=0;b(remove)=strcmp(termination,'bleed');
end
assert(all(d+r+b<=1));
k=physical(p,d,r,b,td,ts);
k.read=read*diag(r);
end

function k=physical(p,d,r,b,td,ts)
% 状态顺序 qX qY vX vY uX uY Vxp Vyp Vxn Vyn。最后四项除以 vs。
% Hs 由速度决定端电流，Hd' 由端电压决定广义力。Cc 跨同轴两端。
w=2*pi*p.f0;H=[eye(2);-eye(2)];Hd=diag(td)*H;Hs=diag(ts)*H;
[K,D]=mechanical(p);cap=p.cp*eye(4)+p.cc*(H*H');vs=w*p.q0*p.rRead;
gd=diag(d)/p.rOn;gr=diag(r)/p.rRead;gb=diag(b)*(p.cp/p.tauBleed-p.g0);
A=zeros(12);A(1:2,3:4)=w*eye(2);
A(3:4,1:4)=[-K -D];A(3:4,7:10)=p.b*p.rRead*Hd';
A(5:6,[5 6 11 12])=[-eye(2) eye(2)]/p.tauDrive;
A(7:10,3:10)=cap\[-Hs/p.rRead gd*H*p.driveGain/vs -(gd+gr+gb+p.g0*eye(4))];
Z=expm(p.Ts*A);k.A=Z(1:10,1:10);k.G=Z(1:10,11:12);k.C=vs*diag(gr);
k.cap=cap;k.vs=vs;
end

function [K,D]=mechanical(p)
w=2*pi*p.f0;W=w+2*pi*p.dfHz;
R=@(a)[cos(a) -sin(a);sin(a) cos(a)];
K=R(p.modalAxis)*diag([W-pi*p.splitHz W+pi*p.splitHz].^2/w)*R(p.modalAxis)';
D=R(p.dampingAxis)*diag(w/p.Q+[2 -2]*p.dampingHalfDiff)*R(p.dampingAxis)';
D=D+4*p.B*p.omega*[0 -1;1 0];
end

function R=motionReciprocity(p,td,ts)
% 端压独立钳位的运动导纳 Y(s) = b*s*Hs*(s²I+sD+wK)^(-1)*Hd'。
w=2*pi*p.f0;z=1i*w;H=[eye(2);-eye(2)];[K,D]=mechanical(p);
Y=p.b*z*diag(ts)*H*((z*z*eye(2)+z*D+w*K)\(H'*diag(td)));
R=abs([Y(3,1)/Y(1,3)-1 Y(4,2)/Y(2,4)-1]);
end

function err=checkKernel(p)
% 基线只关掉额外频差、速率和阻尼不均，比较归一化变换回端电压后的 5x6 子块。
p.dfHz=0;p.splitHz=0;p.dampingHalfDiff=0;p.omega=0;
p.modalAxis=0;p.dampingAxis=0;
err=0;one=ones(4,1);index=[1 3 5 7 9];
for mode=2:3
    [~,K]=plant85_coeffs(p,mode);
    for m=1:4
        if mode==2
            k=slotKernel(p,mode,1,0,one,one,'parallel');
        else
            k=physical(p,one*(m==1),one*(m==2),one*(m==3),one,one);
        end
        S=diag([1 1 1 k.vs k.vs]);
        F=S*[k.A(index,index) k.G(index,1)]/blkdiag(S,1);
        err=max(err,max(abs(F-K(:,1:6,m)),[],'all'));
    end
end
end

function d=score(dual,single,matched,cut)
% 双链以同一组 X/Y 样本时标拟合，另列双链双轴同时使用完整窗的敏感性。
N=size(single.volts,2);ix=(cut+1):800;iy=ix+800;d.clipUsed=0;
e=[];t=[];win=[];d.four=0;d.five=0;d.loadFit=0;d.memoryResidual=0;
for f=1:2
    x=dual.volts(:,:,f);y=single.volts(:,:,f);z=matched.volts(:,:,f);
    d.clipUsed=d.clipUsed+nnz(single.hit([ix iy],:,f));
    b=getAngle([estimate(x(:,1:N),ix) estimate(x(:,N+1:end),iy)]);
    g=getAngle([estimate(y,ix) estimate(y,iy)]);
    h=getAngle([estimate(z,ix) estimate(z,iy)]);
    % 同窗、同端接时两者只差由 C/V 初始状态带来的指数项。单独检验量化前的恒等式。
    ax=dual.analog(:,:,f);ay=single.analog(:,:,f);
    dv=[ay(ix,:)-ax(ix,1:N) ay(iy,:)-ax(iy,N+1:end)];
    d.memoryResidual=max(d.memoryResidual,max(abs(dv-single.poles(1).^((0:numel(ix)-1)')*dv(1,:)),[],'all'));
    % 四列只拟合 C/V 极点。五列另加与 settling88 同一标称输入极点，检验未选端接变化。
    for k=1:2
        p=single.poles(1:k);
        bf=getAngle([estimate(x(:,1:N),ix,p) estimate(x(:,N+1:end),iy,p)]);
        gf=getAngle([estimate(y,ix,p) estimate(y,iy,p)]);
        if k==1
            d.four=max(d.four,max(abs(angleErr(gf,bf))));
        else
            hf=getAngle([estimate(z,ix,p) estimate(z,iy,p)]);
            d.five=max(d.five,max(abs(angleErr(gf,bf))));
            d.loadFit=max(d.loadFit,max(abs(angleErr(gf,hf))));
        end
    end
    e=[e angleErr(g,b)];t=[t angleErr(g,h)]; %#ok<AGROW>
    win=[win angleErr(b,getAngle(dual.both(:,:,f)))]; %#ok<AGROW>
end
d.err=max(abs(e));d.rms=sqrt(mean(e.^2));d.term=max(abs(t));d.window=max(abs(win));
end

function y=estimate(V,idx,poles)
t=(1200+idx(:)-1)*(2*pi/800);
% 丢弃部分窗后 sin/cos/DC 不再正交，拟合时联合解三列。
A=[sin(t) cos(t) ones(size(t))];
if nargin==3,A=[A poles.^((0:numel(t)-1)')];end
b=A\V(idx,:);y=b(1,:)+1i*b(2,:);
end

function beta=getAngle(xy)
x=xy(:,1:end/2);y=xy(:,end/2+1:end);
z=abs(x).^2-abs(y).^2+2i*real(x.*conj(y));
assert(all(abs(z)>1e-10,'all'),'接近零的差分信号不能评分。');
beta=angle(z)/4;
end

function e=angleErr(a,b)
e=1e6*angle(exp(4i*(a-b)))/4;
end

function z=commonRatio(x)
a=x(:,1:end/2);b=x(:,end/2+1:end);
z=norm(a+b,'fro')/norm(a-b,'fro');
end

function z=relative(x,y)
z=norm(x-y,'fro')/norm(x,'fro');
end
