function [xNew,yNew,iX,iY]=head85_step(x,y,uX,uY,omega,split,temp,d,r,b,nX,nY,p,mode,K)
% 载波头离线一步。x、y 各为五个私有状态，顺序与 plant85_coeffs 对齐。
% 驱动 V、角速度 rad/s、频差 Hz、温度 °C、开关电平和热噪声加速度 1/s 各自独立。
% 更新前取检测电流。只有共享电极在读出窗之外断开，固定检测电极始终接通。
if mode==3
    iX=(x(4)-x(5))*r/(2*p.rRead);
    iY=(y(4)-y(5))*r/(2*p.rRead);
    if d,slot=1;elseif r,slot=2;elseif b,slot=3;else,slot=4;end
else
    iX=-x(5)/p.rRead;iY=-y(5)/p.rRead;slot=1;
end
w=2*pi*p.f0;
dw=2*pi*p.dfHz+w*p.tempSlope*(temp-25);
D=pi*split;
common=(dw*(2*w+dw)+D^2)/w;
deviation=2*(w+dw)*D/w;
axial=deviation*cos(2*p.modalAxis);
shear=deviation*sin(2*p.modalAxis);
c=2*p.dampingHalfDiff*cos(2*p.dampingAxis);
s=2*p.dampingHalfDiff*sin(2*p.dampingAxis);
spin=4*p.B*omega;
cx=-(common-axial)*x(1)+shear*y(1)-c*x(2)+(spin-s)*y(2);
sx=-(common-axial)*x(2)+shear*y(2)+c*x(1)-(spin-s)*y(1);
cy=-(common+axial)*y(1)+shear*x(1)+c*y(2)-(spin+s)*x(2);
sy=-(common+axial)*y(2)+shear*x(2)-c*y(1)+(spin+s)*x(1);
xNew=update(x,uX,cx,sx,nX,K,slot);
yNew=update(y,uY,cy,sy,nY,K,slot);
end

function z=update(x,u,c,s,a,K,j)
% 每行的物理贡献按固定顺序逐项求和。K 仅作常系数读取。
z=zeros(5,1);
for i=1:5
    z(i)=K(i,1,j)*x(1)+K(i,2,j)*x(2)+K(i,3,j)*x(3)+K(i,4,j)*x(4)+K(i,5,j)*x(5)...
        +K(i,6,j)*u+K(i,7,j)*c+K(i,8,j)*s+K(i,9,j)*a;
end
end
