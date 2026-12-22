function [p,seed,freeze,group]=case85d(id)
% 第85D号全温(-40..+85 C)、全Q(24k..30k)、低速双向与故障严格划分表：
%   1..12  : 训练集静止全温全Q网格 (T in {-40,0,25,60,85}, Q in {24000,30000})
%  13..20  : 训练集双向速度对 (±24, ±48 urad/s 跨温跨Q)
%  21..28  : 盲留出静止测试集 (未见温度 -20/+5/+52 C, 未见 Q=27000, 极端老化工况及斜坡)
%  29..38  : 盲留出双向速度测试对 (±7, ±10, ±16, ±32 urad/s 跨未见温区与老化Q)
%  39..40  : 盲留出上游共模探针前后冻结故障测试 (老化 Q=27000 + 温变斜坡)
p=carrier85_params();p.frames=3400;p.omega=0;p.tempRate=0;freeze=0;
seed=95000+10*id;
if id<=12
    group='train_static';
    Tlist=[-40 0 25 60 85  -40 0 25 60 85  25 25];
    Qlist=[30000 30000 30000 30000 30000  24000 24000 24000 24000 24000  30000 30000];
    Blist=[0 14 0 28 39  18 0 31 9 0  22 44];
    Rlist=[0 0 0 0 0  0 0 0 0 0  0.03 -0.03];
    p.tempC=Tlist(id);p.Q=Qlist(id);p.tempRate=Rlist(id);
    if Blist(id)>0,p.E0=1e-6;p.betaDeg=Blist(id);end
elseif id<=20
    group='train_pair';
    j=ceil((id-12)/2);d=2*mod(id,2)-1; % odd -> +1? wait: id=13 -> -1, id=14 -> +1
    d=2*mod(id+1,2)-1;
    spd=[24 48 24 24];
    Tlist=[25 25 -40 85];
    Qlist=[30000 30000 24000 24000];
    Blist=[13 33 21 38];
    p.omega=d*spd(j)*1e-6;p.tempC=Tlist(j);p.Q=Qlist(j);
    p.E0=1e-6;p.betaDeg=Blist(j);
    seed=95200+10*j; % 正反对共种子分离奇偶项
elseif id<=28
    group='holdout_static';
    k=id-20;
    Tlist=[-20  5  52  -40  25  85  25.11 -40];
    Qlist=[27000 27000 27000 24000 24000 24000 27000 30000];
    Blist=[17 35 24  29 11 41  0 15];
    Rlist=[0 0 0  0 0 0  -0.035 0.05];
    p.tempC=Tlist(k);p.Q=Qlist(k);p.tempRate=Rlist(k);
    if Blist(k)>0,p.E0=1e-6;p.betaDeg=Blist(k);end
elseif id<=38
    group='holdout_pair';
    j=ceil((id-28)/2);d=2*mod(id+1,2)-1; % 29->-1, 30->+1, ...
    spd=[7 10 16 32 10];
    Tlist=[25 25 52 -20 85];
    Qlist=[30000 30000 27000 27000 24000];
    Blist=[11 26 23 38 19];
    Rlist=[0.045 -0.02 -0.022 0.021 0];
    p.omega=d*spd(j)*1e-6;p.tempC=Tlist(j);p.Q=Qlist(j);p.tempRate=Rlist(j);
    p.E0=1e-6;p.betaDeg=Blist(j);
    seed=95500+10*j;
elseif id<=40
    group='holdout_fault';
    p.tempC=25.11;p.tempRate=-0.15;p.Q=27000;
    freeze=id-38; % 1=探针后冻结, 2=探针前冻结 (同 #85C id=18/19 0.15 C/s 温变斜率叠加老化 Q=27000)
    seed=95000+10*39;
else
    error('未知 85D 工况编号 %d',id);
end
end
