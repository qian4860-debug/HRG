function [hXI,hYI,hXQ,hYQ,dE,dQ,dP,dPsi,uE,uQ,uP]=wa_controller( ...
    iX,iY,qX,qY,E,Q,R,S,phi,intE,intQ,intP,psi,virtual,p)
% 三个独立 PI，抗饱和反馈是限幅后减去限幅前。PLL 输出 Hz，积分相位用 rad。
ok=E>=p.energyThreshold && hypot(R,S)>=p.angleThreshold && p.loopEnable~=0;
[uE,dE]=loop(p.energyTarget-E,intE,p.energyKp,p.energyKi,p.energyLimit,p.antiWindup,ok);
[uQ,dQ]=loop(-Q/max(E,p.energyThreshold),intQ,p.quadKp,p.quadKi,p.quadLimit,p.antiWindup,ok);
[uP,dP]=loop(phi,intP,p.pllKp,p.pllKi,p.pllLimitHz,p.antiWindup,ok);
dPsi=2*pi*uP;
r=2*p.bryan*virtual;
xi=uE*iX+uQ*qY+r*iY; yi=uE*iY-uQ*qX-r*iX;
xq=uE*qX-uQ*iY+r*qY; yq=uE*qY+uQ*iX-r*qX;
[hXI,hXQ]=rotate(p.drive(1,1)*xi+p.drive(1,2)*yi,p.drive(1,1)*xq+p.drive(1,2)*yq,psi);
[hYI,hYQ]=rotate(p.drive(2,1)*xi+p.drive(2,2)*yi,p.drive(2,1)*xq+p.drive(2,2)*yq,psi);
end
function [y,di]=loop(e,i,kp,ki,lim,kaw,ok)
raw=kp*e+i; y=max(-lim,min(lim,raw));
di=ki*e+kaw*(y-raw);
if ~ok, y=0; di=0; end
end
function [i,q]=rotate(x,y,a)
i=x*cos(a)-y*sin(a); q=x*sin(a)+y*cos(a);
end
