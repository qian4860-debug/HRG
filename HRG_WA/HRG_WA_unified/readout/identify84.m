function [edge,code,weak,evidence,margin,refNow,precision,allowed,pair,deltaRef,...
    independent,cleanAnchor,restored]=identify84(az,phi2,bn,bd,val,live,age,accepted,cm,cv,ct,p)
% 同步观测器。cm 是独立鉴频器报出的区间平均共模偏移 mHz，cv 有效位，ct 零基端点。
% 原始相邻差用于事件检测，可信锚点只由审核通过的报文写入。无效期不能更新锚点。
n=numel(az);N=p.N;assert(N==425 && p.fs==1700);
c=cos(az-p.axis4);d=phi2(N+1:end)-phi2(1:end-N);
w=[zeros(N,1);atan2(sin(d),cos(d))*(p.fs*1000/(2*pi*N))];
edge=false(n,1);weak=edge;allowed=edge;pair=edge;independent=edge;restored=edge;
code=zeros(n,1);evidence=code;margin=code;deltaRef=code;trend=code;cleanAnchor=code;
prevRaw=50;prevClean=50;last=-1;pass=false;dirty=false;seen=false;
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
        if edge(i)
            weak(i)=~strong;
            if strong
                % 一阶有限超前，限制高频噪声放大。时间常数是一项待验证的机理假设。
                lead=p.useInertia==1 || (p.useInertia==2 && lastPhysical && z0*lastS<0);
                z=z0+lead*p.inertia*(z0-lastS);B=p.boxBound;usable=true;
            else
                usable=independent(i) && abs(c(t))>=p.minCos;
                z=0;B=0;
                if usable
                    z=(w(t)-y-prevClean*(c(t)-g)+2*(cm(i)-prevCM))/c(t);
                    B=(p.phaseFloor+2*p.commonError)/abs(c(t));
                end
            end
            evidence(i)=z;
            if usable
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
        % 首次起机无先验。此后缺包时禁止无证据的大跳写入锚点。
        resume=~seen || pair(i) || dist<p.jump;
        permit=restored(i) || (~dirty && resume && (~edge(i) || code(i)==1));
        seen=true;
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
