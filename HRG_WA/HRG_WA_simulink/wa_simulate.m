function [time,angle,rate,energy,quad,pll,valid]=wa_simulate(p)
% 独立标量 RK4 参考。连续四个慢包络和三个控制积分及 NCO 相位各自更新。
% 外部按信号分别返回时间序列。角度和速率只在每个步长起点采样，不读真值。
root=fileparts(mfilename('fullpath'));run(fullfile(root,'startup.m'));
if nargin<1,p=wa_parameters();end
v=wa_values(p); h=p.Ts; time=(0:h:p.duration)'; n=numel(time);
angle=zeros(n,1);rate=angle;energy=angle;quad=angle;pll=angle;valid=false(n,1);
xI=v.xI0;yI=v.yI0;xQ=v.xQ0;yQ=v.yQ0;intE=0;intQ=0;intP=0;psi=0;
old=0;theta=0;speed=0;lock=false;
% 在 RK4 的拍首、半拍、拍尾分别线性插值。三路外部信号各自独立。
q=(0:2*(n-1))'*(h/2);q=min(q,v.wa_profileTime(end));
rateIn=interp1(v.wa_profileTime,v.wa_omega_table,q);
tempIn=interp1(v.wa_profileTime,v.wa_temperature_table,q);
virtIn=interp1(v.wa_profileTime,v.wa_virtualRate_table,q);
for k=1:n
    t=time(k);
    [axI,ayI,axQ,ayQ,aintE,aintQ,aintP,apsi,E,Q,R,S,f]=rhs(t,xI,yI,xQ,yQ,intE,intQ,intP,psi,p,v.wa_sineAmp,v.wa_sineW,rateIn(2*k-1),tempIn(2*k-1),virtIn(2*k-1));
    [old,theta,speed,lock,valid(k)]=wa_nav_step(E,R,S,old,theta,speed,lock,virtIn(2*k-1),p);
    angle(k)=theta; rate(k)=speed; energy(k)=E;quad(k)=Q;pll(k)=f;
    if k==n,break;end
    [bxI,byI,bxQ,byQ,bintE,bintQ,bintP,bpsi]=rhs(t+h/2,...
        xI+h/2*axI,yI+h/2*ayI,xQ+h/2*axQ,yQ+h/2*ayQ,...
        intE+h/2*aintE,intQ+h/2*aintQ,intP+h/2*aintP,psi+h/2*apsi,p,v.wa_sineAmp,v.wa_sineW,rateIn(2*k),tempIn(2*k),virtIn(2*k));
    [cxI,cyI,cxQ,cyQ,cintE,cintQ,cintP,cpsi]=rhs(t+h/2,...
        xI+h/2*bxI,yI+h/2*byI,xQ+h/2*bxQ,yQ+h/2*byQ,...
        intE+h/2*bintE,intQ+h/2*bintQ,intP+h/2*bintP,psi+h/2*bpsi,p,v.wa_sineAmp,v.wa_sineW,rateIn(2*k),tempIn(2*k),virtIn(2*k));
    [dxI,dyI,dxQ,dyQ,dintE,dintQ,dintP,dpsi]=rhs(t+h,...
        xI+h*cxI,yI+h*cyI,xQ+h*cxQ,yQ+h*cyQ,...
        intE+h*cintE,intQ+h*cintQ,intP+h*cintP,psi+h*cpsi,p,v.wa_sineAmp,v.wa_sineW,rateIn(2*k+1),tempIn(2*k+1),virtIn(2*k+1));
    xI=xI+h*(axI+2*bxI+2*cxI+dxI)/6;
    yI=yI+h*(ayI+2*byI+2*cyI+dyI)/6;
    xQ=xQ+h*(axQ+2*bxQ+2*cxQ+dxQ)/6;
    yQ=yQ+h*(ayQ+2*byQ+2*cyQ+dyQ)/6;
    intE=intE+h*(aintE+2*bintE+2*cintE+dintE)/6;
    intQ=intQ+h*(aintQ+2*bintQ+2*cintQ+dintQ)/6;
    intP=intP+h*(aintP+2*bintP+2*cintP+dintP)/6;
    psi=psi+h*(apsi+2*bpsi+2*cpsi+dpsi)/6;
end
end

function [dxI,dyI,dxQ,dyQ,dintE,dintQ,dintP,dpsi,E,Q,R,S,f]=rhs(t,xI,yI,xQ,yQ,intE,intQ,intP,psi,p,amp,w,omega,temp,virtual)
[ix,iy,qx,qy,E,Q,R,S,~,phi]=wa_measure(xI,yI,xQ,yQ,psi,p);
[hxi,hyi,hxq,hyq,dintE,dintQ,dintP,dpsi,~,~,f]=wa_controller(...
    ix,iy,qx,qy,E,Q,R,S,phi,intE,intQ,intP,psi,virtual,p);
[dxI,dyI,dxQ,dyQ]=wa_modal(xI,yI,xQ,yQ,hxi,hyi,hxq,hyq,omega+amp*sin(w*t),temp,p);
end
