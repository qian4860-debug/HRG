function [fcA,fcB,diff_mrad,valid]=track93_phase(p,iA,qA,iB,qB,T_hat,enabled)
% 只消费已经量化的同相、正交分量，温度估计和资格。不使用见证真实参数。
% 输出为折回 25℃ 的两条基极点，以及相对标定基线的相位变化差 A−B。
w=2*pi*p.f0/p.fs;dT=T_hat(:)-25;ready=enabled(:)==1;
[a,okA]=inverse(iA(:),qA(:),p.fcA0,p.tcA);
[b,okB]=inverse(iB(:),qB(:),p.fcB0,p.tcB);
valid=double(ready & abs(dT)<=70 & okA & okB);
[fcA,da]=filterone(a,p.fcA0);
[fcB,db]=filterone(b,p.fcB0);
diff_mrad=da-db;
    function [f,ok]=inverse(i,q,f0,tc)
        ok=i>=.34 & i<=.86 & q>=-.35 & q<=-.08;
        i(~ok)=.6;q(~ok)=-.2;
        f=log(cos(w)-sin(w)*(i./q))*(p.fs/(2*pi)).*(1+dT*tc);
        ok=ok & f>=.995*f0 & f<=1.005*f0;
    end
    function [y,phi]=filterone(x,f0)
        y=zeros(size(x));s=f0;
        for j=1:numel(y)
            if ~ready(j)
                s=f0;
            elseif valid(j)
                s=s+(x(j)-s)/32;
            end
            y(j)=s;
        end
        z=exp((-2*pi/p.fs)*y);z0=exp(-2*pi*f0/p.fs);
        phi=(atan2(-z*sin(w),1-z*cos(w))-atan2(-z0*sin(w),1-z0*cos(w)))*1000;
    end
end
