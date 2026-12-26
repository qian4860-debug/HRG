function [edge,code,weak,evidence,margin,refNow,precision,allowed,pair,deltaRef,...
    independent,cleanAnchor,restored,smallEdge,innovation,localDrift,...
    jointFault,cautionHold,epRefOut,uPhaseOut,audit86]=identify92(az,phi2,bn,bd,val,live,age,accepted,cm,cv,ct,w86,p)
% 第92号。原有参考和 S3 输入已转为 50 mHz 局部坐标。保留 86B 的事件和健康判别。
% p.center92 是独立单表资格的频差中心，单位 mHz。弱角几何项恢复物理频差。
assert(isfield(p,'center92') && isscalar(p.center92) && isfinite(p.center92));
centerOffset=p.center92-50;
n=numel(az);N=p.N;assert(N==425 && p.fs==1700);
gate86=(cv(:)==1 & w86.valid(:)==1 & w86.t1(:)==ct(:));
cmMax=900;if isfield(p,'cmLimit'),cmMax=p.cmLimit;end
audit86=bound86b(cm,w86.witness,gate86,accepted,ct,w86.budget,...
    w86.w3,w86.w3Valid,w86.w3T1,w86.w3Budget,p.triMargin,cmMax);

% 与 patch92_phase 一一对应。超出单帧 ±π 的相位跳变仍不可辨。
c=cos(az-p.axis4);
d=diff([0;phi2(:)]);step=atan2(sin(d),cos(d));
w=zeros(n,1);win=0;scale=p.fs*1000/(2*pi*N);
for j0=1:n
    win=win+step(j0);
    if j0>N,win=win-step(j0-N);end
    w(j0)=win*scale;
end
edge=false(n,1);weak=edge;allowed=edge;pair=edge;independent=edge;restored=edge;
code=zeros(n,1);evidence=code;margin=code;deltaRef=code;trend=code;cleanAnchor=code;
smallEdge=edge;innovation=code;localDrift=code;
jointFault=edge;cautionHold=edge;epRefOut=code;uPhaseOut=-ones(n,1);

prevRaw=50;prevClean=50;last=-1;pass=false;dirty=false;seen=false;
slope=0;warm=0;mute=0;provisioned=false;prevX=0;x2=0;x3=0;quiet=0;shortLock=false;pred=0;lockedSlope=0;
a=0;b=0;g=0;y=0;prevCM=0;prevOK=false;lastS=0;v=0;lastPhysical=false;

% 固定9抽头(K=4, M=8)累积相位寄存器，与原生Simulink 9个UnitDelay逐拍完全一致
P_ref=0;P_comb=0;P_cw=0;
zRef=zeros(9,1);zComb=zeros(9,1);zCw=zeros(9,1);pCnt=0;

for i=1:n
    if ~live(i)
        pass=false;last=-1;v=0;pCnt=0;P_ref=0;P_comb=0;P_cw=0;zRef(:)=0;zComb(:)=0;zCw(:)=0;
    elseif accepted(i)
        t=i-age(i);f=val(i);r=bn(t)/N;k=bd(t)/N;
        cmMax=900;if isfield(p,'cmLimit'),cmMax=p.cmLimit;end
        valid=p.useCommon==1 && cv(i)==1 && ct(i)==t-1 && abs(cm(i))<=cmMax;
        pair(i)=last>0 && t-last==N;
        j=f-prevRaw;
        if pair(i),deltaRef(i)=j;end
        major=pair(i) && abs(j)>=p.jump;
        independent(i)=pair(i) && valid && prevOK;
        strong=abs(k)>=p.kHi;
        z0=0;
        if pair(i) && strong,z0=(r-a-(prevClean-50)*(k-b))/k;end
        usable=strong || (independent(i) && abs(c(t))>=p.minCos);
        z=z0;B=p.boxBound;wRes=0;cmTerm=0;
        if ~strong && usable
            wRes=w(t)-y-(prevClean+centerOffset)*(c(t)-g);
            cmTerm=2*(cm(i)-prevCM);
            z=(wRes+cmTerm)/c(t);
            B=(p.phaseFloor+2*p.commonError)/abs(c(t));
        end
        x=j-slope;q=z-slope;
        if pair(i),innovation(i)=x;localDrift(i)=slope;end
        provisioned=provisioned || independent(i);

        % 伸缩累积相位创新 (K=4, M=8): e_P = P_now - (Z1+Z2+Z3+Z4)/4 - (5/16)*(Z1 - Z9)
        if ~pair(i)
            pCnt=0;P_ref=0;P_comb=0;P_cw=0;zRef(:)=0;zComb(:)=0;zCw(:)=0;
        end
        pRefNow=P_ref+(f-50);
        pCombNow=P_comb+(w(t)+2*cm(i));
        pCwNow=P_cw+(cm(i)-w86.witness(i));
        phaseReady=(pCnt>=9) && pair(i) && ~dirty && (mute==0);
        ePRef=0;ePPhys=0;ePU=-1;
        if phaseReady
            ePRef=pRefNow-0.25*(zRef(1)+zRef(2)+zRef(3)+zRef(4))-0.3125*(zRef(1)-zRef(9));
            epRefOut(i)=ePRef;
            if ~strong && usable && audit86.usable(i) && w86.budgetPhase(i)>=0
                ePPhys=(pCombNow-0.25*(zComb(1)+zComb(2)+zComb(3)+zComb(4))-0.3125*(zComb(1)-zComb(9)))/c(t);
                ePCw=pCwNow-0.25*(zCw(1)+zCw(2)+zCw(3)+zCw(4))-0.3125*(zCw(1)-zCw(9));
                ePU=abs(ePCw)+w86.budgetPhase(i);
                uPhaseOut(i)=ePU;
            end
        end

        joint=usable && abs(x)>=p.smallAssist && abs(q)>=p.corrob && q*x>0;
        smooth4=((x+1.21875*prevX)+.921875*x2)+.40625*x3;
        if quiet>=3 && abs(slope)<=.05
            byRef=abs(smooth4)>=p.smooth4 && abs(x)>=p.floor4 && smooth4*x>0;
        else
            byRef=abs(x+.75*prevX)>=p.smallTrigger && abs(x)>=p.smallAssist;
        end
        byPhase=phaseReady && abs(ePRef)>=p.epThr && abs(x)>=p.epXMin && (ePRef*x>0);
        byReturn=dirty && shortLock && pair(i) && abs(x)>=0.042 && abs(f-prevClean)<=0.08;

        smallEdge(i)=p.useSmall==1 && provisioned && pair(i) && ~major && warm>=6 && mute==0 && ...
            (byRef || joint || byPhase || byReturn);
        edge(i)=major || smallEdge(i);

        if edge(i)
            weak(i)=~strong;
            if major && strong
                lead=p.useInertia==1 || (p.useInertia==2 && lastPhysical && z0*lastS<0);
                z=z0+lead*p.inertia*(z0-lastS);
            end
            evidence(i)=z;
            certified=usable && (strong || audit86.usable(i));
            if certified && ~strong
                B=(p.phaseFloor+2*audit86.U(i))/abs(c(t));
            end
            if certified && smallEdge(i)
                if strong
                    dA=abs(q);
                    lower=max(.07,.25*abs(x));upper=2.5*abs(x);
                    if dA<=.04,code(i)=-1;margin(i)=.04-dA;
                    else
                        margin(i)=min(dA-lower,upper-dA);
                        if x*q>0 && margin(i)>0,code(i)=1;end
                    end
                elseif phaseReady && ePU>=0 && byPhase && ~byRef
                    dP=abs(ePPhys-ePRef);dA=abs(ePPhys);
                    minSep=max(p.minSepPhase,4*ePU/abs(c(t)));
                    margin(i)=abs(dP-dA)-minSep;
                    if min(dP,dA)<=p.phaseFit && margin(i)>0
                        code(i)=sign(dA-dP);
                    end
                else
                    dP=abs(q-x);dA=abs(q);
                    minSep=max(p.smallMargin,4*audit86.U(i)/abs(c(t)));
                    margin(i)=abs(dP-dA)-minSep;
                    if min(dP,dA)<=p.smallFit && margin(i)>0
                        code(i)=sign(dA-dP);
                    end
                end
            elseif certified
                margin(i)=abs(j)-2*B;
                if margin(i)>0
                    if abs(z-j)<=B,code(i)=1;
                    elseif abs(z)<=B,code(i)=-1;end
                end
            end

            % 双层共同失效防护：Layer-1 同相抵消守卫 + Layer-2 正交三源污染标志
            if ~strong && audit86.jointTri(i)
                jointFault(i)=true;code(i)=0;
            elseif ~strong && code(i)==1 && major
                cancelAmbig=(abs(cmTerm)>max(p.cancelCmMin,p.cancelCmFrac*abs(j*c(t)))) && ...
                            (abs(wRes)<max(p.cancelWMax,p.cancelWFrac*abs(j*c(t))));
                if cancelAmbig && ~audit86.w3Confirmed(i)
                    jointFault(i)=true;code(i)=0;
                end
            end
        end

        % 解耦首包审慎保持：仅拦截可疑亚门限首包进入融合与覆写锚点，不触发edge也不破坏累积相位
        cautionHold(i)=~edge(i) && ~dirty && phaseReady && (abs(ePRef)>=p.cautionThr);

        dist=abs(f-prevClean);
        restored(i)=dirty && dist<p.jump && ((edge(i) && dist<=p.recoverBand) || dist<=p.phaseFloor);
        if shortLock
            forecast=prevClean+max(-p.maxCoast,min(p.maxCoast,pred-prevClean));
            restored(i)=dirty && abs(f-forecast)<=p.shortBack && dist<p.jump;
        end
        resume=~seen || pair(i) || dist<p.jump;
        permit=restored(i) || (~dirty && resume && (~edge(i) || code(i)==1));
        seen=true;

        if pair(i) && ~edge(i) && ~dirty && mute==0
            x3=x2;x2=prevX;prevX=x;quiet=min(quiet+1,3);
            % 始终连续推进伸缩累积相位（不跳过 cautionHold 包，保证内点噪声严格对消）
            P_ref=pRefNow;P_comb=pCombNow;P_cw=pCwNow;
            zRef=[P_ref;zRef(1:8)];zComb=[P_comb;zComb(1:8)];zCw=[P_cw;zCw(1:8)];
            pCnt=min(pCnt+1,9);
        else
            prevX=0;x2=0;x3=0;quiet=0;
            if permit && edge(i) && code(i)==1
                pCnt=0;P_ref=0;P_comb=0;P_cw=0;zRef(:)=0;zComb(:)=0;zCw(:)=0;
            end
        end
        if permit
            shortLock=false;
        elseif ~dirty && smallEdge(i)
            shortLock=true;lockedSlope=slope;pred=prevClean+2*slope;
        elseif shortLock
            pred=pred+lockedSlope;
        end
        if ~pair(i)
            warm=0;mute=0;slope=0;
        else
            warm=min(warm+1,6);
            if ~edge(i) && ~dirty && mute==0 && ~cautionHold(i)
                slope=max(-p.trendCap,min(p.trendCap,slope+.25*x));
            end
            if major,mute=2;else,mute=max(0,mute-1);end
        end
        if pair(i) && permit && ~cautionHold(i) && ~edge(i) && pass
            v=max(-p.trendCap,min(p.trendCap,(v+j)*.5));
        else
            v=0;
        end
        pass=permit && ~cautionHold(i);dirty=~permit;
        if permit && ~cautionHold(i),prevClean=f;end
        prevRaw=f;a=r;b=k;y=w(t);g=c(t);last=t;lastS=z0;
        prevCM=cm(i);prevOK=valid;lastPhysical=code(i)==1;
    end
    cleanAnchor(i)=prevClean;trend(i)=v;allowed(i)=live(i) && pass;
end
h=(age+N*.5)/N;
refNow=val+p.useTrend*trend.*h;
precision=1./(p.sigmaRef^2+(p.useAge*p.dynamicSigma*h).^2);
end
