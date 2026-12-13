function [dXI,dYI,dXQ,dYQ]=wa_plant_rhs(xI,yI,xQ,yQ,hXI,hYI,hXQ,hYQ,omega,temp,p)
% 双模态慢包络，指令为四个电极固定分量，转速单位 rad/s，温度单位 ℃。
% 阻尼与刚度方向用四倍物理角，科氏项的转向和 Bryan 解算互逆。
r=2*p.bryan*omega;
f=p.detuningHz+p.f0*p.temperatureCoeff*(temp-p.referenceTemperature) ...
    +p.duffingHz*(xI*xI+yI*yI+xQ*xQ+yQ*yQ);
dx=-p.gamma-.5*p.dgamma*cos(4*p.dampingAxis);
dy=-p.gamma+.5*p.dgamma*cos(4*p.dampingAxis);
cross=-.5*p.dgamma*sin(4*p.dampingAxis);
hx=2*pi*f-pi*p.splitHz*cos(4*p.stiffnessAxis);
hy=2*pi*f+pi*p.splitHz*cos(4*p.stiffnessAxis);
hc=-pi*p.splitHz*sin(4*p.stiffnessAxis);
dXI=dx*xI+(cross+r)*yI-hx*xQ-hc*yQ+hXI;
dYI=dy*yI+(cross-r)*xI-hy*yQ-hc*xQ+hYI;
dXQ=dx*xQ+(cross+r)*yQ+hx*xI+hc*yI+hXQ;
dYQ=dy*yQ+(cross-r)*xQ+hy*yI+hc*xI+hYQ;
end
