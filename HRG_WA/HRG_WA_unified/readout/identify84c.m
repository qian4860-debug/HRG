function [edge,code,weak,evidence,margin,refNow,precision,allowed,pair,deltaRef,...
    independent,cleanAnchor,restored,smallEdge,innovation,localDrift]=identify84c(az,phi2,bn,bd,val,live,age,accepted,cm,cv,ct,p)
% 同步观测器。cm 是独立鉴频器报出的区间平均共模偏移 mHz，cv 有效位，ct 零基端点。
% 原始相邻差用于事件检测，可信锚点只由审核通过的报文写入。无效期不能更新锚点。
n=numel(az);N=p.N;assert(N==425 && p.fs==1700);
% 可选第 86 号旁证只作用于定类，保留原检测器，不影响无此字段的旧版回放。
adaptive=isfield(p,'bound86');
if adaptive
    w86=p.bound86;
    gate86=(cv(:)==1 & w86.valid(:)==1 & w86.t1(:)==ct(:));
    audit86=bound86(cm,w86.witness,gate86,accepted,ct,w86.budget);
end
c=cos(az-p.axis4);d=phi2(N+1:end)-phi2(1:end-N);
w=[zeros(N,1);atan2(sin(d),cos(d))*(p.fs*1000/(2*pi*N))];
edge=false(n,1);weak=edge;allowed=edge;pair=edge;independent=edge;restored=edge;
code=zeros(n,1);evidence=code;margin=code;deltaRef=code;trend=code;cleanAnchor=code;
prevRaw=50;prevClean=50;last=-1;pass=false;dirty=false;seen=false;
% 用已完成的平静报文预测局部斜率。冷起机、非相邻包和大边沿后的两包不对小事件定类。
smallEdge=edge;innovation=code;localDrift=code;
slope=0;warm=0;mute=0;provisioned=false;prevX=0;x2=0;x3=0;quiet=0;shortLock=false;pred=0;lockedSlope=0;
a=0;b=0;g=0;y=0;prevCM=0;prevOK=false;lastS=0;v=0;lastPhysical=false;
for i=1:n
    if ~live(i)
        pass=false;last=-1;v=0;
    elseif accepted(i)
        t=i-age(i);f=val(i);r=bn(t)/N;k=bd(t)/N;
        valid=p.useCommon==1 && cv(i)==1 && ct(i)==t-1 && abs(cm(i))<=900;
        pair(i)=last>0 && t-last==N;
        j=f-prevRaw;
        if pair(i),deltaRef(i)=j;end
        edge(i)=pair(i) && abs(j)>=p.jump;
        independent(i)=pair(i) && valid && prevOK;
        strong=abs(k)>=p.kHi;
        z0=0;
        if pair(i) && strong,z0=(r-a-(prevClean-50)*(k-b))/k;end
        usable=strong || (independent(i) && abs(c(t))>=p.minCos);
        z=z0;B=p.boxBound;
        if ~strong && usable
            z=(w(t)-y-prevClean*(c(t)-g)+2*(cm(i)-prevCM))/c(t);
            B=(p.phaseFloor+2*p.commonError)/abs(c(t));
        end
        % 小信号只在局部漂移已建立时启用。大边沿保留第一阶段独立判据。
        major=edge(i);x=j-slope;q=z-slope;
        if pair(i),innovation(i)=x;localDrift(i)=slope;end
        joint=usable && abs(x)>=p.smallAssist && abs(q)>=p.corrob && q*x>0;
        % 流内至少取得过一对独立同步报文，才启用小信号判别。已启用后的失效保留拒判。
        provisioned=provisioned || independent(i);
        % 白相位测量噪声经二阶差分和 1/4 斜率反馈后着色。连续三次安静更新且趋势绝对值不超过 0.05 mHz 时
        % 使用最小方差四抽头近似权重。门控要求本拍同号实际变化，禁止仅靠历史触发。
        smooth4=((x+1.21875*prevX)+.921875*x2)+.40625*x3;
        if quiet>=3 && abs(slope)<=.05
            byRef=abs(smooth4)>=p.smooth4 && abs(x)>=p.floor4 && smooth4*x>0;
        else
            byRef=abs(x+.75*prevX)>=p.smallTrigger && abs(x)>=p.smallAssist;
        end
        smallEdge(i)=p.useSmall==1 && provisioned && pair(i) && ~major && warm>=6 && mute==0 && ...
            (byRef || joint);
        edge(i)=major || smallEdge(i);
        if edge(i)
            weak(i)=~strong;
            if major && strong
                lead=p.useInertia==1 || (p.useInertia==2 && lastPhysical && z0*lastS<0);
                z=z0+lead*p.inertia*(z0-lastS);
            end
            evidence(i)=z;
            certified=usable && (~adaptive || strong || audit86.usable(i));
            if certified && ~strong && adaptive
                B=(p.phaseFloor+2*audit86.U(i))/abs(c(t));
            end
            if certified && smallEdge(i)
                % 经验残差试验。当前证据必须接近且明确偏向唯一机制，此余量不等价于确定误差界。
                dP=abs(q-x); dA=abs(q);
                minimum=p.smallMargin;
                if ~strong && adaptive
                    minimum=max(minimum,4*audit86.U(i)/abs(c(t)));
                end
                margin(i)=abs(dP-dA)-minimum;
                if strong
                    % S3 对临近端点的窄脉冲有拖尾。以独立静态残差带和同极性比例带分开，留出拒判区。
                    lower=max(.07,.25*abs(x));upper=2.5*abs(x);
                    if dA<=.04,code(i)=-1;margin(i)=.04-dA;
                    else
                        margin(i)=min(dA-lower,upper-dA);
                        if x*q>0 && margin(i)>0,code(i)=1;end
                    end
                elseif min(dP,dA)<=p.smallFit && margin(i)>0
                    code(i)=sign(dA-dP);
                end
            elseif certified
                margin(i)=abs(j)-2*B;
                if margin(i)>0
                    if abs(z-j)<=B,code(i)=1;
                    elseif abs(z)<=B,code(i)=-1;end
                end
            end
        end
        % 隔离期间原始差变小不能自动放行。恢复仅比较干净锚点，保留回落沿的来源码。
        % 回归锚点且出现回归边沿，或进入更窄的静态残差带，防止半窗污染被当作恢复。
        dist=abs(f-prevClean);
        restored(i)=dirty && dist<p.jump && ((edge(i) && dist<=p.recoverBand) || dist<=p.phaseFloor);
        % 小异常的第二个等高包即便在 0.30 mHz 内也不得解锁。锁定时截取斜率，禁止学习故障。
        if shortLock
            % 限制外推距离，防止长时间隔离时的预测值漂入下一次反号故障。
            forecast=prevClean+max(-p.maxCoast,min(p.maxCoast,pred-prevClean));
            restored(i)=dirty && abs(f-forecast)<=p.shortBack && dist<p.jump;
        end
        % 首次起机无先验。此后缺包时禁止无证据的大跳写入锚点。
        resume=~seen || pair(i) || dist<p.jump;
        permit=restored(i) || (~dirty && resume && (~edge(i) || code(i)==1));
        seen=true;
        % 前一创新用于抑制公共相位端点在相邻差中反号的噪声。事件或缺口立即清记忆。
        if pair(i) && ~edge(i) && ~dirty && mute==0
            x3=x2;x2=prevX;prevX=x;quiet=min(quiet+1,3);
        else
            prevX=0;x2=0;x3=0;quiet=0;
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
            if ~edge(i) && ~dirty && mute==0
                slope=max(-p.trendCap,min(p.trendCap,slope+.25*x));
            end
            if major,mute=2;else,mute=max(0,mute-1);end
        end
        if pair(i) && permit && ~edge(i) && pass
            v=max(-p.trendCap,min(p.trendCap,(v+j)*.5));
        else
            v=0;
        end
        pass=permit;dirty=~permit;
        if permit,prevClean=f;end
        prevRaw=f;a=r;b=k;y=w(t);g=c(t);last=t;lastS=z0;
        prevCM=cm(i);prevOK=valid;lastPhysical=code(i)==1;
    end
    cleanAnchor(i)=prevClean;trend(i)=v;allowed(i)=live(i) && pass;
end
h=(age+N*.5)/N;
refNow=val+p.useTrend*trend.*h;
precision=1./(p.sigmaRef^2+(p.useAge*p.dynamicSigma*h).^2);
end
