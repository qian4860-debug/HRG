function out=rank87(dest)
% 第87号选通自校准的条件辨识试验。单独运行，不调用 Simulink，不读取闭环机械真值。
% 只用基础 MATLAB。角为驻波方位 rad，按 pi/2 等价，表中误差单位为 urad。
% R 为被动读数，H 是独立测得的已知激励响应。仅有 R 时严禁从真值补 H。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if ~isfolder(dest),mkdir(dest);end
% 每状态两位分别为物理换向、双链交换。4、5 额外分别表示单换 AFE、单换 DAC。
spec={
    'Fixed',0,'base',4,0;
    'AfeOnly',[0 4],'base',5,0;
    'DacOnly',[0 5],'base',5,0;
    'AfeDac',[0 1],'base',6,0;
    'Electrodes',[0 2],'base',6,0;
    'Paired',[0 3],'base',7,1;
    'Three',[0 1 2],'base',8,1;
    'Four',0:3,'base',8,1;
    'PassiveFour',0:3,'passive',5,0;
    'Mode3PairSwap',[0 1],'aggregate',6,1;
    'Mode3IndividualHypothesis',0:3,'singleEnd',8,1;
    'UnknownAxisAdmittance',0:3,'axis',8,0;
    'Nonreciprocal',0:3,'nonrec',10,0;
    'IndependentRoutes',0:3,'paths',16,0;
    'IdenticalReciprocalRoutes',0:3,'sharedPaths',11,1;
    'VariablePerFrame',0:3,'arbitrary',11,0;
    'Affine0123',0:3,'affine',9,1;
    'Affine0132',[0 1 3 2],'affine',10,1;
    'Affine0312',[0 3 1 2],'affine',10,1};
for k=1:size(spec,1)
    [M,R,C]=equations(spec{k,2},spec{k,3});
    r=irank(M);flags=false(1,6);
    for j=1:6,flags(j)=irank([M;C(j,:)])==r;end
    assert(r==spec{k,4} && flags(end)==spec{k,5},'秩或目标可辨性不符 %s',spec{k,1});
    info(k)=struct('caseName',spec{k,1},'states',sprintf('S%d',spec{k,2}),...
        'unknowns',size(M,2),'rankR',irank(R),'rankAll',r,'nullity',size(M,2)-r,...
        'afe',flags(1),'dac',flags(2),'xPolarity',flags(3),'yPolarity',flags(4),...
        'axisElectrode',flags(5),'logAmplitudeRatio',flags(6)); %#ok<AGROW>
end
% 解析见证。读出/传递响应按 X,Y 交错，矩阵中 R 和 H 同乘 2。
[A,~,C]=equations([0 3],'base');
z=[.5 -.5 .5 -.5 -.25 .25 -.25 .25];
assert(isequal(z*(A/2),C(6,:)));
[B,~,C]=equations([0 1],'base');
v=[1 -1 zeros(1,6) 1 0 0]';assert(all(B*v==0) && C(6,:)*v==1);
[D,~,C]=equations(0:3,'axis');
v=[1 1 zeros(1,6) -1 0 -2 0]';assert(all(D*v==0) && C(6,:)*v==-1);
% 旧 #35 反例是两极、两链、八条自由路径，不套用到四极路由上。
mini=[repmat(kron(eye(2),ones(2,1)),2,1),repmat(eye(2),4,1),eye(8)];
assert(irank(mini)==8 && irank([mini;1 -1 zeros(1,10)])==9);
T=struct2table(info);writetable(T,fullfile(dest,'rank87_design.csv'));
O=orders();writetable(O,fullfile(dest,'rank87_order.csv'));
W=weighting();writetable(W,fullfile(dest,'rank87_nodes.csv'));
P=phasor();writetable(P,fullfile(dest,'rank87_phasor.csv'));
J=paired();writetable(J,fullfile(dest,'rank87_paired.csv'));
out=struct('release',version('-release'),'source','conditional observation model, no carrier loop',...
    'nDesigns',height(T),'orderCount',height(O),'affineFull',nnz(O.rankAll==10),...
    'angleGrid',4096,'rawPeak_urad',P.rawPeak(2),'angleMeanPeak_urad',P.angleMeanPeak(2),...
    'phasorMeanPeak_urad',P.phasorMeanPeak(2),'correctedPeak_urad',P.eqPeak(2),...
    'axisUnknownPeak_urad',J.peak(2),'pairedPeak_urad',J.peak(1),...
    'wrongBracket_urad',P.eqPeak(P.test=="MixedRoles"),'observedDesigns',info);
f=fopen(fullfile(dest,'rank87.json'),'w','n','UTF-8');assert(f>=0);
guard=onCleanup(@()fclose(f));
fprintf(f,'%s\n',jsonencode(out,'PrettyPrint',true));
disp(T(:,{'caseName','unknowns','rankR','rankAll','logAmplitudeRatio'}));disp(J);
end

function [M,R,C]=equations(order,model)
% 四极、两驱动、两接收、两轴模态幅值、一个机械导纳，均为对数绝对值。
% 列 1:4 = X+,X-,Y+,Y-。乘 2 保留整系数，线性漂移时间为居中帧号。
n=numel(order);p=11;
switch model
    case 'axis',p=12;
    case 'nonrec',p=15;
    case 'paths',p=27;
    case 'sharedPaths',p=19;
    case 'affine',p=13;
    case 'arbitrary',p=11+2*(n-1);
end
E=eye(p);R=zeros(2*n,p);H=R;
switching=[0 0 0;0 1 1;1 0 0;1 1 1;0 1 0;0 0 1];
for t=1:n
    state=switching(order(t)+1,:);
    for a=0:1
        i=2*t-1+a;d=2*a+1+state(1);s=2*a+2-state(1);
        js=xor(state(2),a);jd=xor(state(3),a);
        drive=E(d,:);sense=E(s,:);
        if strcmp(model,'aggregate')
            % 轴内一对差分合成。等权对称点下 ln(theta+ + theta-) 的局部雅可比。
            drive=(drive+sense)/2;sense=drive;
        elseif strcmp(model,'singleEnd')
            % 假设另有逐极可选的同端激励和独立传递响应。
            drive=sense;
        end
        R(i,:)=sense+E(7+js,:)+E(9+a,:);
        H(i,:)=sense+drive+E(7+js,:)+E(5+jd,:)+E(11,:);
        switch model
            case 'axis'
                H(i,:)=H(i,:)-E(11,:)+E(11+a,:);
            case 'nonrec'
                H(i,:)=H(i,:)+E(11+d,:);
            case {'paths','sharedPaths'}
                % 每极可接两条链。仅在驱、检同一路由且损耗相同时合用一个未知量。
                is=12+2*(s-1)+js;id=12+2*(d-1)+jd+8*strcmp(model,'paths');
                R(i,:)=R(i,:)+E(is,:);H(i,:)=H(i,:)+E(is,:)+E(id,:);
            case 'affine'
                R(i,:)=R(i,:)+(t-(n+1)/2)*E(12+a,:);
            case 'arbitrary'
                if t>1,R(i,:)=R(i,:)+E(12+2*(t-2)+a,:);end
        end
    end
end
R=2*R;M=[R;2*H];if strcmp(model,'passive'),M=R;end
C=[E(7,:)-E(8,:);E(5,:)-E(6,:);E(1,:)-E(2,:);E(3,:)-E(4,:);...
    E(1,:)+E(2,:)-E(3,:)-E(4,:);E(9,:)-E(10,:)];
end

function r=irank(A)
% 整数消元，每行除去最大公因子。断言中间整数乘积和相减均在精确范围内。
assert(all(A==fix(A),'all'));orig=A;r=0;
for j=1:size(A,2)
    p=find(A(r+1:end,j)~=0,1);if isempty(p),continue;end
    p=p+r;r=r+1;A([r p],:)=A([p r],:);
    for i=r+1:size(A,1)
        if A(i,j)==0,continue;end
        assert(max(abs(A([i r],:)),[],'all')<2^25);
        row=A(r,j)*A(i,:)-A(i,j)*A(r,:);
        g=0;for v=abs(row(row~=0)),g=gcd(g,v);end
        A(i,:)=row/max(g,1);
    end
end
assert(r==rank(orig));
end

function O=orders()
% 全部24种排序。按每周期包含回到第一状态计位翻转，混合差给出对数斜率的时间杠杆。
seq=sortrows(perms(0:3));coef=[1 -1 -1 1];t=(-1.5:1.5)';
for k=1:size(seq,1)
    v=seq(k,:);[A,~,C]=equations(v,'affine');r=irank(A);
    bits=bitxor(v,v([2:4 1]));cost=sum(bitget(bits,1)+bitget(bits,2));
    h=coef(v+1)*t;assert(r==9+(h~=0));
    full=irank([A;C;zeros(2,11) eye(2)])==r;
    assert(full==(h~=0) && irank([A;C(6,:)])==r);
    % 每帧对数幅值独立同方差时，直接斜率估计的标准差为 2 sigma/|h|。
    pole=NaN;error=NaN;
    if h~=0
        x=[.01 -.02 .03 -.04 -.01 .01 .03 -.03 -.5 -.1 .04 .00024 -.00018]';
        Y=A*x/2;measure=reshape(Y(1:8),2,4);
        error=max(abs(measure*coef(v+1)'/h-x(12:13)));
        pole=2/abs(h);assert(error<1e-13);
    end
    sv=svd(A/2);
    rec(k)=struct('order',sprintf('S%d',v),'bitChanges',cost,'timeWeight',h,'rankAll',r,...
        'allContrasts',full,'slopeNoiseGain',pole,'slopeAbsError',error,...
        'sigmaNonzero',sv(r),'condObservable',sv(1)/sv(r)); %#ok<AGROW>
end
O=struct2table(rec);assert(nnz(O.rankAll==10)==16 && nnz(O.bitChanges==4)==8);
end

function W=weighting()
% 固定绝对噪声的局部灵敏度示例。H 独立且等权，R 的线性幅值雅可比随模态投影衰减。
% 零投影时删去该轴对数读出行，绝不对零值取对数。此处条件数不代表整机噪声放大。
[A,~,C]=equations([0 1 3 2],'base');
beta=(0:.125:89.875)';N=numel(beta);effective=zeros(N,1);target=effective;small=effective;
for i=1:N
    w=abs([cosd(2*beta(i));sind(2*beta(i))]);
    J=[repmat(w,4,1);ones(8,1)].*(A/2);
    effective(i)=rank(J);target(i)=rank([J;C(6,:)])==effective(i);
    s=svd(J);small(i)=s(8);
end
assert(nnz(target==0)==2 && all(effective(target==1)==8));
W=table(beta,effective,target,small,'VariableNames',{'beta_deg','effectiveRank','ratioObservable','sigma8'});
end

function T=phasor()
% 同一绝对时刻的直通/交换，及夹逼插值。每状态均按物理轴重排实测复 I/Q。
% 先用完整定向角误差做基线，盲平均取同一局部分支。角前校正取中心帧 S1。
cfg={ % 测试名，幅值差，通道相差 rad，角速率 rad/s，中心频偏 Hz，附加误差
    "Gain2",.02,0,0,0,"none";
    "Report43",.04,.03,0,0,"none";
    "Literal172",.04,deg2rad(1.72),0,0,"none";
    "ElectrodeOnly",.04,.03,0,0,"electrode";
    "SwitchedRoute",.04,.03,0,0,"route";
    "Offset",.04,.03,0,0,"offset";
    "MixedRoles",.04,.03,0,0,"wrongRole"};
for om=[-0.5 -.05 -1e-5 0 1e-5 .05 .5]
    for df=[.2 -10 11.25]
        cfg(end+1,:)={"Motion",.04,.03,om,df,"none"}; %#ok<AGROW>
    end
end
beta=(0:4095)'*(pi/8192);dt=1/1700;B=.277;
for j=1:size(cfg,1)
    C=cfg(j,:);test=C{1};d=C{2}/2;phi=C{3};omega=C{4};df=C{5};extra=C{6};
    c1=1+d;c2=(1-d)*exp(1i*phi);
    % 这里只研究一对固定物理读出极的电子链交换。S1 位于 t=0，S0 位于前后两端。
    field=@(t)exp(2i*pi*df*t)*[cos(2*(beta-B*omega*t)),sin(2*(beta-B*omega*t))];
    z=field(0).*[c2 c1];a=field(-dt).*[c1 c2];b=field(dt).*[c1 c2];
    switch extra
        case "electrode"
            z=z.*[1.03 .97];a=a.*[1.03 .97];b=b.*[1.03 .97];
        case "route"
            z(:,1)=z(:,1)*1.005;
        case "offset"
            z=z+[.001 0];a=a+[0 .001];b=b+[0 .001];
        case "wrongRole"
            % 同轴负极已归一，S2 的两正极相对其分别偏高3%、偏低3%。
            b=b.*[1.03 .97];
    end
    x1=z(:,1);y1=z(:,2);m=(a+b)/2;x0=m(:,1);y0=m(:,2);
    r=ratio(x0,y0,x1,y1);early=ratio(a(:,1),a(:,2),x1,y1);
    % 两侧同一物理路由。用实测双轴内积的相位估计半个跨窗公共相移。
    % 仅适用于两侧投影内积未翻号、跨两窗相移小于 pi、路由相位稳定。
    cross=sum(conj(a).*b,2);assert(min(abs(cross))>.5);psi=angle(cross)/2;
    center=(a.*exp(1i*psi)+b.*exp(-1i*psi))/2;
    rAligned=ratio(center(:,1),center(:,2),x1,y1);
    aligned=angleError(stokes(x1./rAligned,y1),beta);
    p0=stokes(x0,y0);p1=stokes(x1,y1);raw=angleError(p0,beta);
    angleMean=(raw+angleError(p1,beta))/2;phasorMean=angleError(p0+p1,beta);
    eq=angleError(stokes(x1./r,y1),beta);noBracket=angleError(stokes(x1./early,y1),beta);
    rec(j)=struct('test',test,'m',2*d,'phase_rad',phi,'omega_rad_s',omega,'df_Hz',df,...
        'rawPeak',max(abs(raw)),'angleMeanPeak',max(abs(angleMean)),...
        'angleMeanRms',sqrt(mean(angleMean.^2)),'phasorMeanPeak',max(abs(phasorMean)),...
        'eqPeak',max(abs(eq)),'alignedPeak',max(abs(aligned)),'unbracketedPeak',max(abs(noBracket)),...
        'rawH4',harm(raw,beta,4),'angleMeanH8',harm(angleMean,beta,8),...
        'phasorMeanH8',harm(phasorMean,beta,8),'eqH4',harm(eq,beta,4),...
        'eqH8',harm(eq,beta,8),'ratioMaxDiff',max(abs(r-c2/c1))); %#ok<AGROW>
end
T=struct2table(rec);
assert(max(T.alignedPeak(T.test=="Motion"))<.01 && max(T.eqPeak(T.test=="Motion"))>100);
assert(all(T.eqPeak(1:3)<1e-8) && all(T.eqPeak(4:7)>1));
assert(abs(T.angleMeanRms(1)-17.67767)<1e-3 && abs(T.angleMeanPeak(2)-43.8316)<1e-3);
assert(abs(T.rawPeak(2)-10003.548)<.01 && abs(T.angleMeanPeak(3)-43.758)<.001);
end

function r=ratio(x0,y0,x1,y1)
den=abs(x0).^2+abs(y1).^2;
% 本组输入为单位振幅。实际更新须另设能量和有效性门。
assert(min(den)>.5);r=(conj(x0).*x1+conj(y1).*y0)./den;
end

function s=stokes(x,y)
s=abs(x).^2-abs(y).^2+2i*real(conj(x).*y);
end

function e=angleError(s,beta)
assert(min(abs(s))>1e-12);e=angle(s.*exp(-4i*beta))*2.5e5;
end

function v=harm(err,beta,n)
v=2*abs(mean(err.*exp(-1i*n*beta)));
end

function T=paired()
% S0 与 S3 的几何平均。估计器仅取模拟传感器读数和独立响应，按理想线性驻波取相对符号。
% 符号判定要求复增益相对相移已落在 +/-90 度内，交叉乘积可辨符号。
beta=(0:4095)'*pi/8192;motion=[cos(2*beta) sin(2*beta)];
E=[1.03 .98;.97 1.02];S=[1.02 .98*exp(.03i)];D=[1.04 .96];
for k=1:6
    cases=["Reciprocal" "Admittance" "Nonreciprocal" "IndependentPath" "SignAlias" "Quadrature"];
    GM=[1 1];asym=[1 1];route=[1 1];sense=S;wave=motion;
    switch k
        case 2,GM(1)=1.01;
        case 3,asym(1)=1.01;
        case 4,route(2)=.995;
        case 5,sense(2)=-S(2);
        case 6,wave=wave+1i*.1*[-motion(:,2) motion(:,1)];
    end
    % 同一轴换极同时换电子链。输入中 H0/H3 是已知试探信号的归一化传递测量。
    R0=wave.*(E(:,2)'.*sense.*route);
    R3=wave.*(E(:,1)'.*fliplr(sense));
    H0=prod(E,2)'.*sense.*D.*GM.*asym.*route;
    H3=prod(E,2)'.*fliplr(sense).*fliplr(D).*GM.*asym;
    q=sqrt(abs(R0.*R3))./(abs(H0.*H3).^.25);
    s=sign(real(conj(R0(:,1)).*R0(:,2)));
    % 只在非零投影处需要符号。两轴任一为零时，交叉项本身为零。
    recovered=q(:,1).^2-q(:,2).^2+2i*s.*q(:,1).*q(:,2);
    e=angleError(recovered,beta);
    rec(k)=struct('test',cases(k),'peak',max(abs(e)),'rms',sqrt(mean(e.^2)),...
        'h4',harm(e,beta,4),'h8',harm(e,beta,8),'at22_5',e(1025)); %#ok<AGROW>
end
T=struct2table(rec);
assert(T.peak(1)<1e-8 && all(T.peak(2:end)>1));
% 独立检测路径仅作用在一个状态，H 同时变动。剩余幂次为 1/2 - 1/4。
assert(abs(T.at22_5(4)-1e6*(atan(.995^.25)/2-pi/8))<1e-6);
assert(abs(T.at22_5(2)-1e6*(atan(sqrt(1.01))/2-pi/8))<1e-6);
end
