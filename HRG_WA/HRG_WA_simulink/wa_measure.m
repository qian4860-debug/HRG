function [iX,iY,qX,qY,E,Q,R,S,L,phi]=wa_measure(xI,yI,xQ,yQ,psi,p)
% X、Y 同步检测。每路独立混频和基波压缩，后续不变量仅取实标量。
[iX,qX]=axisIQ(p.detect(1,1)*xI+p.detect(1,2)*yI,p.detect(1,1)*xQ+p.detect(1,2)*yQ,psi+p.detectPhase(1),p);
[iY,qY]=axisIQ(p.detect(2,1)*xI+p.detect(2,2)*yI,p.detect(2,1)*xQ+p.detect(2,2)*yQ,psi+p.detectPhase(2),p);
ex=iX*iX+qX*qX; ey=iY*iY+qY*qY;
E=ex+ey; Q=2*(iX*qY-qX*iY); R=ex-ey; S=2*(iX*iY+qX*qY);
L=2*(iX*qX+iY*qY); phi=.5*atan2(L,iX*iX-qX*qX+iY*iY-qY*qY);
end
function [i,q]=axisIQ(x,y,phase,p)
i=x*cos(phase)+y*sin(phase); q=y*cos(phase)-x*sin(phase);
k=1+.75*p.detectCubic*(i*i+q*q); i=k*i; q=k*q;
if p.iqBits>0
    s=(2^(p.iqBits-1)-1)/p.iqFullScale;
    i=round(max(-p.iqFullScale,min(p.iqFullScale,i))*s)/s;
    q=round(max(-p.iqFullScale,min(p.iqFullScale,q))*s)/s;
end
end
