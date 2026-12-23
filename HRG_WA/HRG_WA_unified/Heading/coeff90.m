function [f,K]=coeff90(p,mode,id)
% 第90号表头离散系数：继承 coeff87 全部压电互易 KCL 物理，并支持 Mode 3 宽温 Cp(T) 漂移与自适应泄放对照。
% 当 p.cpTc==0 时与 coeff87 逐位完全等价。
assert(isscalar(mode) && ismember(mode,1:3));
cpTc=0;if isfield(p,'cpTc'),cpTc=p.cpTc;end
bleedAdapt=0;if isfield(p,'bleedAdapt'),bleedAdapt=p.bleedAdapt;end
pm=p;
if cpTc~=0
    dT=pm.tempC-25;
    scaleCp=1+cpTc*dT;
    pm.cp=p.cp*scaleCp;
    % 固定泄放电阻 R_bleed = tauBleed0 / Cp0 时，tauBleed(T) = tauBleed0 * (Cp(T)/Cp0)；
    % 开启自适应泄放 (bleedAdapt==1) 时，数字切阻/脉冲跟踪使 tauBleed(T) 恢复标称 tauBleed0。
    if bleedAdapt==0
        pm.tauBleed=p.tauBleed*scaleCp;
    else
        pm.tauBleed=p.tauBleed;
    end
end
[f,K]=coeff87(pm,mode,id);
end
