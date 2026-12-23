function cal=calibrate90_two_temp(key,calCsv)
% 仅使用隔离台架两个端点温度 (-40 C 与 +85 C) 提取各通道物理模型 (fc0, g0, tc, tx, delay)，
% 将 25 C 以及 -20/0/+55 C 全部留作严格盲留出温点！
if nargin<2
    calCsv=fullfile(fileparts(mfilename('fullpath')),'cal89.csv');
end
C=readtable(calCsv,'TextType','string');
z1=C(C.key==key & C.temp==-40,:);
z2=C(C.key==key & C.temp==85,:);
z25=C(C.key==key & C.temp==25,:); % 仅用于独立盲测核验，绝不参与拟合！
assert(height(z1)==1 && height(z2)==1 && z1.ok==1 && z2.ok==1);
dT1=-40-25; dT2=85-25;

% 从两点增益 g(T) = g0*(1 + tc*(T-25)) 精确反演 tc 与 g0，并用极点 fc(T) = fc0/(1 + tc*(T-25)) 独立交叉检验
for id=['A' 'B']
    g1=z1.(['g' id]); g2=z2.(['g' id]);
    f1=z1.(['fc' id]); f2=z2.(['fc' id]);
    tc_g=(g2-g1)/(g1*dT2-g2*dT1);
    tc_f=(f1-f2)/(f2*dT2-f1*dT1);
    assert(abs(tc_g-tc_f)<1e-6,'通道 %s 增益与极点温漂物理不一致: %.3e',id,abs(tc_g-tc_f));
    tc=0.5*(tc_g+tc_f);
    g0=0.5*(g1/(1+tc*dT1)+g2/(1+tc*dT2));
    fc0=0.5*(f1*(1+tc*dT1)+f2*(1+tc*dT2));
    cal.(['fc' id '0'])=fc0;
    cal.(['g' id '0'])=g0;
    cal.(['tc' id])=tc;
    cal.(['delay' id])=z1.(['delay' id]);
    cal.(['tx' id])=2/(z1.(['d' id])+z2.(['d' id]));
    % 25 C 独立盲测误差（ppm）
    if height(z25)==1
        cal.(['blind25_fc' id '_ppm'])=1e6*abs(fc0/z25.(['fc' id])-1);
        cal.(['blind25_g' id '_ppm'])=1e6*abs(g0/z25.(['g' id])-1);
    end
end
target=max([cal.delayA cal.delayB 5]);
cal.align=target-5;
cal.fixA=target-cal.delayA;
cal.fixB=target-cal.delayB;
% 25 C 静态初始系数（热观测尚未就绪前安全兜底）
p=carrier85_params();
pNom=exp(-2*pi*20000*p.Ts);
cal.repole=pNom;
for id=['A' 'B']
    pa=exp(-2*pi*cal.(['fc' id '0'])*p.Ts);
    alp=(1-pNom)/(cal.(['g' id '0'])*(1-pa));
    cal.(['alpha' id])=alp;
    cal.(['beta' id])=-alp*pa;
end
end
