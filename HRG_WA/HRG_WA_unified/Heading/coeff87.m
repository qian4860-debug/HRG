function [f,K]=coeff87(p,mode,id)
% 第87号各轴独立压电互易的分段解析离散系数。仅在建图或扫参时求解，SLX 只保存命名标量。
% 每轴顺序为 q/q0、dq/(w*q0)、驱动级电压、正负端对 COM 的电压（V）。
% K 的列依次为上述五态、DAC 电压、余弦和正弦扰动、恒定热噪声加速度（1/s）。
% 槽 1/2/3/4 为驱动/读出/泄放/悬空。非复用另以槽2表示反向分工，物理端电压状态连续。
% 修改 cc、E0、betaDeg 后重算 f 并向 SimulationInput 的模型工作区逐项传入。
assert(isscalar(mode) && ismember(mode,1:3));
if ~isfield(p,'E0'),p.E0=1;end
assert(p.E0>=0 && p.cp>0 && p.cc>=0 && p.Ts>0 && p.Q>0);
w=2*pi*p.f0;h=p.Ts;
f.h85x0=sqrt(p.E0)*cosd(2*p.betaDeg);
f.h85y0=sqrt(p.E0)*sind(2*p.betaDeg);
K=zeros(5,9,4);
if id=='X',e=p.ex;cc=p.cx;ro=p.ron(1);else,e=p.ey;cc=p.cy;ro=p.ron(2);end
% 后验试验允许按轴调整驱动级的静态增益。该台架调节不改变四个电极的压电互易系数。
stage=1;if isfield(p,'stageX'),stage=p.(['stage' id]);end
C=[p.cp*cc(1)+p.cc -p.cc;-p.cc p.cp*cc(2)+p.cc];
% 端点有符号等量反向注入。电容矩阵反解后在采样前写入两端，直通时无额外电荷。
dv=C\[p.qinj;-p.qinj];f.(['injP' id])=dv(1);f.(['injN' id])=dv(2);
f.(['read' id])=1/(p.rRead+ro-10);
for slot=1:4
    if mode~=3
        d=double([slot~=2;slot==2]);r=1-d;b=0;
    else
        d=double(slot==1)*ones(2,1);r=double(slot==2)*ones(2,1);b=double(slot==3);
    end
    A=zeros(9);A(1,2)=w;A(2,1:2)=[-w -w/p.Q];
    A(2,4:5)=(p.b/(w*p.q0))*[e(1) -e(2)];
    A(3,[3 6])=[-1 1]/p.tauDrive;
    % 机械反作用及端间电容同时进入 KCL，极性与第83号连续核一致。
    loss=p.g0+b*(p.cp/p.tauBleed-p.g0)+d/ro+r/(p.rRead+ro-10);
    A(4:5,2:5)=C\[w*p.q0*[-e(1);e(2)],p.driveGain*stage/ro*(d.*[1;-1]),-diag(loss)];
    % 机械小扰动在拍内沿标称旋转传播，避免把相位校正固定在拍首。
    % 热噪声和 DAC 是拍内恒值，其他扰动按 Fcos*cos(w*t)+Fsin*sin(w*t) 解析积分。
    A(2,[7 9])=1;A(7,8)=w;A(8,7)=-w;
    D=expm(h*A);K(:,:,slot)=D(1:5,:);
    if mode~=3 && slot>2,continue;end
    for i=[1 2 4 5]
        for j=1:9
            f.(sprintf('h87%sk%d%d%d',id,slot,i,j))=D(i,j);
        end
    end
end
% 驱动级为独立单极点，所有槽共用该行。
f.h85k133=K(3,3,1);f.h85k136=K(3,6,1);
end
