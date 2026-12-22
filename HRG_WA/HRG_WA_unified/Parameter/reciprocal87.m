function [x,y]=reciprocal87(mode,Hx,Hy,rhoX,rhoY)
% 独立传递标定的条件对照。默认模拟读数由标称台架的静态两极对产生。
% H 是驱检同一电子增益积与共同机械导纳下的电压响应。rho 是同轴角色电压比。
% 并非从在线运动观测反演。除相对增益可辨外，固定总增益规范 sqrt(XY)=1。
if nargin==1
    if mode==3,Hx=1.0201;Hy=.9801;rhoX=1;rhoY=1;
    else,Hx=1.0197;Hy=.9797;rhoX=1.03/.99;rhoY=.97/1.01;end
end
assert(min([Hx Hy rhoX rhoY])>0);
r=sqrt(Hx/Hy)*(sqrt(rhoX)+1/sqrt(rhoX))/(sqrt(rhoY)+1/sqrt(rhoY));
x=1/sqrt(r);y=sqrt(r);
end
