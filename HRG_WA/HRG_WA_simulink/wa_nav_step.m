function [last,angle,rate,anchor,valid,rim]=wa_nav_step(E,R,S,oldPhase,oldAngle,oldRate,wasLocked,virtual,p)
% 单拍导航。相位解缠后按 Bryan 系数换算机体角，虚拟进动只扣除一次。
% 缺测时冻结，重获仅建立新相位锚点，不追补缺失段的转角。
phase=atan2(S,R); rim=phase/4;
valid=E>p.energyThreshold && hypot(R,S)>p.angleThreshold; anchor=valid;
angle=oldAngle; rate=oldRate; last=oldPhase;
if ~valid, return; end
last=phase;
if wasLocked
    change=phase-oldPhase;
    step=-atan2(sin(change),cos(change))/(4*p.bryan)-virtual*p.Ts;
    angle=oldAngle+step;
    rate=oldRate+(1-exp(-p.Ts/p.rateTau))*(step/p.Ts-oldRate);
end
end
