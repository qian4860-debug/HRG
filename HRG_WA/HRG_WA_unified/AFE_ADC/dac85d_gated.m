function [v,state]=dac85d_gated(command,gate,state,a)
% 第85D号槽门控带通误差反馈快DAC（TDM-SG-DEF12）精确MATLAB参考。
% 驱动门关断（gate<0.5）期间冻结二阶带通误差反馈寄存器(H,G)与物理状态，
% 利用 2400 拍空窗恰好等于 3.000 载波周期的同相特性，消除空窗振铃与带内折叠。
% 保持原 12-bit 物理位宽、tauRC、INL 与 floor(Code/64) 35 uV 大进位毛刺硬件规格完全不变。
if nargin<4,a=afeConvPara();end
if nargin<3 || isempty(state),state=zeros(5,1);end
command=double(command(:));gate=double(gate(:));
assert(numel(command)==numel(gate));
n=numel(command);v=zeros(n,1);
g=(a.tauRC/a.Ts)*(1-exp(-a.Ts/a.tauRC));
winv=round(g/(1-g)*4096)/4096;
wloss=round(g*4096)/4096;
h=state(1);z=state(2);prev=state(3);prevStat=state(4);lastSeg=state(5);
for i=1:n
    on=gate(i)>=0.5;
    if ~on
        v(i)=0;
        continue;
    end
    word=round(command(i)*2^24);
    req=word+2*h-floor(h*2^-14)-floor(h*2^-20)-z;
    pred=floor((req-prev)*winv);
    corr=req+pred;
    code=min(2047,max(-2048,floor(corr*2^-12+0.5)));
    ideal=code*4096;
    loss=floor((ideal-prev)*wloss);
    physCode=ideal-loss;
    res=min(4096,max(-4096,req-physCode));
    u=code*2^-11;
    stat=ideal*2^-24+(u*u*u)*(a.inlLSB*2^-12);
    rcArea=(prevStat-stat)*g;
    seg=floor(code/64);
    pol=min(1,max(-1,seg-lastSeg));
    v(i)=(stat+rcArea+pol*a.majorGlitchV)*gate(i);
    z=h;h=res;prev=physCode;prevStat=stat;lastSeg=seg;
end
state=[h;z;prev;prevStat;lastSeg];
end
