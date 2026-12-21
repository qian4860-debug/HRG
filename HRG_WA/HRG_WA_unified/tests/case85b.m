function [p,seed,freeze]=case85b(i)
% 编号是试验管理标识。独立静止校准用1至3及22至30、35至40，4至9复现上版六项挑战，其他工况均不回写参数。
p=carrier85_params();p.frames=3400;p.omega=0;seed=89200;freeze=0;
switch i
    case 1,seed=86500;
    case {2,3}
        seed=86600+i*10;p.E0=1e-6;p.betaDeg=15+20*(i-2);p.tempC=25+.2*(2*i-5);
    case 4
    case 5,p.tempC=25.1;
    case 6,p.tempC=24.9;
    case 7,p.E0=1e-6;p.betaDeg=0;
    case 8,p.E0=1e-6;p.betaDeg=45;
    case 9,p.tempRate=0;
    case {10,11,12},seed=85100;p.omega=1e-5*(i-11);
    case {13,14},p.tempC=-40+125*(i-13);p.frames=850;p.omega=1e-5;seed=85100;
    case {15,16,17},p.tempC=25.07;p.tempRate=-.025;p.betaDeg=31;p.E0=1e-6;p.omega=(i-16)*1e-5;seed=89400;
    case {18,19},freeze=i-17;
    case {20,21},p.tempC=25+5*(2*i-41);seed=89400;
    case {22,23,24,25,26,27,28,29,30}
        offset=[-.36 .38 -.24 .30 .37 -.35 0 -.18 .18];
        beta=[0 0 6 6 41 41 38 25 25];j=i-21;
        seed=87000+10*i;p.tempC=25+offset(j);
        if j>=3,p.betaDeg=beta(j);p.E0=1e-6;end
    case {31,32,33}
        p.E0=1e-6;p.betaDeg=19;p.tempC=24.87;p.tempRate=.018;p.omega=1e-5*(i-32);seed=89700;
    case 34
        p.tempC=25.21;p.tempRate=-.065;seed=89800;
    case {35,36,37,38,39,40}
        j=i-34;offset=[-.2 .2 -.13 .15 -.26 .24];p.tempC=25+offset(j);seed=88000+i*10;
        if j>=3,p.E0=1e-6;p.betaDeg=2+41*(j>=5);end
    otherwise,error('无此试验');
end
end
