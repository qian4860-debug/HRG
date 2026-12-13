function [dx,dy,dvx,dvy]=wa_full_rhs(x,y,vx,vy,omega,acc,temp,fx,fy,p)
% 双模态载波瞬时导数。位移与速度逐标量传递，p 只保存静态表头参数。
% omega 为 rad/s，acc 为 rad/s^2，温度为摄氏度，fx、fy 为单位模态质量上的力。
w=2*pi*(p.f0+p.detuningHz+p.f0*p.temperatureCoeff*(temp-p.referenceTemperature));
d0=2*p.gamma; dc=p.dgamma*cos(4*p.dampingAxis); ds=p.dgamma*sin(4*p.dampingAxis);
k0=w*w; kc=2*pi*w*p.splitHz*cos(4*p.stiffnessAxis); ks=2*pi*w*p.splitHz*sin(4*p.stiffnessAxis);
% J 的两条非对角元符号相反。速度和位移上的旋转系数分别为 4B 和 2B。
dx=vx; dy=vy;
dvx=fx-(d0+dc)*vx-(k0-kc)*x+(4*p.bryan*omega-ds)*vy+(2*p.bryan*acc+ks)*y;
dvy=fy-(d0-dc)*vy-(k0+kc)*y+(-4*p.bryan*omega-ds)*vx+(-2*p.bryan*acc+ks)*x;
end
