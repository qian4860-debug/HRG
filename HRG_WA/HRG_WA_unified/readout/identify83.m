function [edge,code,weak,evidence,margin,refNow,precision,allowed,pair,deltaRef]=...
    identify83(az,phi2,bn,bd,val,live,age,accepted,p)
% 第83号因果判别。四路物理证据均在报文测量端点取值，仅在连续的报文间作差。
% edge 上 +1 表示支持真实频差变化，-1 支持仅参考异常，0 表示拒判。其他帧无事件。
% 2φ 两端点之差取主值，适用条件是每个积分区间相位增量不跨越 ±π。
n=numel(az); N=p.N; assert(N==425 && p.fs==1700);
c=cos(az-p.axis4); w=zeros(n,1);
d=phi2(N+1:end)-phi2(1:end-N);
w(N+1:end)=atan2(sin(d),cos(d))*(p.fs*1000/(2*pi*N));
edge=false(n,1); weak=edge; allowed=edge; pair=edge;
code=zeros(n,1); evidence=code; margin=code; deltaRef=code; trend=code;
last=-1; v=0; pass=false; a=0; b=0; g=0; y=0; prev=50;
for i=1:n
    if ~live(i)
        pass=false; last=-1; v=0;
    elseif accepted(i)
        t=i-age(i); % 一基地址，bn(t) 和 bd(t) 只含截至 t-1 的样点
        r=bn(t)/N; k=bd(t)/N; f=val(i); j=f-prev;
        pair(i)=(last>0 && t-last==N);
        edge(i)=pair(i) && abs(j)>=p.jump;
        if pair(i), deltaRef(i)=j; end
        if edge(i)
            weak(i)=abs(k)<p.kHi;
            if ~weak(i)
                z=(r-a-(prev-50)*(k-b))/k; B=p.boxBound; usable=true;
            else
                usable=abs(c(t))>=p.minCos && p.commonBound>=0;
                z=0; B=0;
                if abs(c(t))>=p.minCos
                    z=(w(t)-y-prev*(c(t)-g))/c(t);
                    B=(p.phaseFloor+2*p.commonBound)/abs(c(t));
                end
            end
            evidence(i)=z;
            if usable
                margin(i)=abs(j)-2*B; % 两种假设的允许区间必须分离
                if margin(i)>0
                    if abs(z-j)<=B, code(i)=1;
                    elseif abs(z)<=B, code(i)=-1;
                    end
                end
            end
        end
        % 禁止用突变、跨缺口或此前隔离的样本学习漂移率。拒判后的正常包可重捕。
        if pair(i) && ~edge(i) && pass
            v=max(-p.trendCap,min(p.trendCap,(v+j)*0.5));
        else
            v=0;
        end
        pass=~edge(i) || code(i)==1;
        a=r; b=k; y=w(t); g=c(t); prev=f; last=t;
    end
    trend(i)=v; allowed(i)=live(i) && pass;
end
% 从区间中心向当帧外推。方差增长只表示设计先验，未声称是实测协方差。
h=(age+0.5*N)/N; refNow=val+trend.*h;
precision=1./(p.sigmaRef^2+(p.dynamicSigma*h).^2);
end
