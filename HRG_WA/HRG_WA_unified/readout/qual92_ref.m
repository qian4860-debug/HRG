function [ok,reason]=qual92_ref(nominal,loaded,slope,F,R,W,leak,check,holdErr,fresh)
% 输入频差和留出共模误差以 mHz 计，斜率以 Hz/°C 计，leak 为幅值比。
% 每一项必须显式地满足条件。比较 NaN/Inf 或负的幅比、绝对误差均拒绝。
v1=fresh==1;
v2=(nominal==50 | nominal==100) & abs(loaded-nominal)<=.05;
v3=abs(F-R)<=.015;
v4=abs(W-loaded)<=.01;
v5=leak>=0 & leak<=.001;
v6=abs(check-slope)<=.00003 & slope>=-.25 & slope<=-.10;
v7=holdErr>=0 & holdErr<=2.4;
v8=abs(.5*(F+R)-loaded)<=.01;
reason=double(~v1)+2*double(~v2)+4*double(~v3)+8*double(~v4)+...
    16*double(~v5)+32*double(~v6)+64*double(~v7)+128*double(~v8);
ok=double(reason==0);
end
