function y=wl_control_tick(u,c)
% 旧拓扑编译时以具名参数设置三路控制器。实际仿真用 wl82_signal 的独立引脚。
% Measured invariants(10), previous state(6), known virtual command, 具名配置。
d=u(1:2)+1i*u(3:4);E=u(5);Q=u(6);state=u(11:16);virtual=u(17);p=c.head;
err=[p.energyTarget-E;-Q/max(E,p.energyThreshold);u(10)];kp=[p.energyKp;p.quadKp;p.pllKp];ki=[p.energyKi;p.quadKi;p.pllKi];
lim=[p.energyLimit;p.quadLimit;p.pllLimitHz];out=zeros(3,1);integ=state(1:3);
valid=p.loopEnable>0&&E>p.energyThreshold&&hypot(u(7),u(8))>p.angleThreshold&&all(isfinite(u(1:10)));
for j=1:3
 if valid
  [out(j),integ(j)]=wl_legacy('pi',err(j),integ(j),kp(j),ki(j),5,lim(j),p.antiWindup,true,p.Ts);
 end
end
if c.controlFractionBits>0,out=round(out*2^c.controlFractionBits)/2^c.controlFractionBits;end
J=[0 -1;1 0];sig=1i*J;
h=out(1)*d+out(2)*sig*d-2*p.bryan*virtual*c.virtualGainCalibration*J*d;
y=[integ;out;real(h);imag(h);out(3);out]; % state6, envelope4, NCO Hz1, diagnostics3
end
