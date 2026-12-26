function [out,peak]=rates93(x,w)
% Match the scalar Sum port order. Cross-check against centered, direct OLS.
x=x(:);out=0*x;U=0;T=0;half=(w-1)*.5;scale=1700e3*12/(w*(w*w-1));
for k=1:numel(x)
    old=0;if k>w,old=x(k-w);end
    T=(U-w*old)+T;
    U=(x(k)-old)+U;
    out(k)=(half*U-T)*scale;
end
if nargout>1
    lag=(0:w-1)'-half;
    centered=x-x(1);
    exact=conv(centered,flipud(lag),'valid')*scale;
    peak=max(abs(exact-out(w:end)));
end
end
