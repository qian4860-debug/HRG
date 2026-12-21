function [ix,iy,qx,qy,ratio,phase,valid,state]=cv86_step(ix,iy,qx,qy,temp,p,state)
% 帧级等式。上一帧导频估计用于当前帧，本帧物理温度只更新下一帧导频读数。
% 首帧传空状态。state仅作MATLAB本地存储，不进入原生模型。
if nargin<7 || isempty(state)
    a=afeConvPara();state.previous=0;state.estimate=1;
    state.w=2*pi*p.f0*p.Ts;state.e=-2*pi*a.fcv*p.Ts;state.v=320e-9*a.Rcv;
    state.h25=state.v*(1-exp(state.e))/(1-exp(state.e-1i*state.w));
    state.tc=a.tempco;
end
raw=state.previous/state.h25;
valid=double(abs(raw)>=.6 && abs(raw)<=1.4);
if valid,state.estimate=state.estimate+(raw-state.estimate)/8;end
ratio=abs(state.estimate);phase=angle(state.estimate);
inverse=conj(state.estimate)/max(.36,min(1.96,ratio^2));
x=(ix+1i*qx)*inverse;y=(iy+1i*qy)*inverse;
ix=real(x);iy=real(y);qx=imag(x);qy=imag(y);
% 模拟校准支路，20位复投影。支路冻结时保留此前读数。
if ~(isfield(p,'pilotHold') && p.pilotHold)
    r=1+state.tc*(temp-25);
    h=state.v*r*(1-exp(state.e/r))/(1-exp(state.e/r-1i*state.w));
    if isfield(p,'pilotTrim'),h=h*p.pilotTrim;end
    if isfield(p,'pilotLag'),h=h*exp(-1i*p.pilotLag);end
    state.previous=round(h*2^19)/2^19;
end
end
