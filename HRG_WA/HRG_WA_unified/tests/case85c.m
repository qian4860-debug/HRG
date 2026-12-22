function [p,seed,freeze,group]=case85c(id)
% 1至40沿用历史定义。41至56为联合标定专用正反对。57至62为独立留出，63至68为老化和故障。
if id<=40
    [p,seed,freeze]=case85b(id);group='previous';return
end
p=carrier85_params();p.frames=3400;p.omega=0;seed=94000+10*id;freeze=0;
if id<=62
    j=ceil((id-40)/2);d=2*mod(id+1,2)-1;
    speed=[24 48 24 48 24 48 24 48 16 32 7];
    beta=[0 4 13 21 26 33 42 0 23 38 11];
    temp=[0 -.17 .2 -.11 .09 .16 -.21 .22 .12 -.15 -.07];
    slope=[.05 .03 -.04 .01 -.035 .02 -.01 -.05 -.022 .021 .045];
    p.omega=d*speed(j)*1e-6;p.tempC=25+temp(j);p.tempRate=slope(j);
    if beta(j)>0,p.E0=1e-6;p.betaDeg=beta(j);end
    seed=93500+j*10;
    if j<=8,group='fit';else,group='new';end
else
    group='thermal';
    switch id
        case {63,64,65}
            T=[-40 25 85];p.tempC=T(id-62);p.tempRate=0;p.Q=24000;
        case {66,67}
            T=[-40 85];p.tempC=T(id-65);p.tempRate=0;
        case 68
            p.tempRate=-.035;p.tempC=25.11;p.Q=27000;
        otherwise,error('未知工况')
    end
end
end
