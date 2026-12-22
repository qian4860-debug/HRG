function p=wa86b_params()
% 第86号第二阶段参数：固定抽头伸缩累积相位创新(K=4, M=8) + 解耦首包审慎保持 +
% 双层共模/旁证共同失效防护(Layer-1同相抵消守卫 + Layer-2正交第三物理域旁证)。
p=wa84c_params();
p.epThr=0.102;        % 伸缩累积相位步进检出门限(高于4 urad噪声4.2 sigma尾)，mHz
p.epXMin=0.045;       % 同极性瞬时创新底限，mHz
p.cautionThr=0.058;   % 首包亚门限审慎保持门限(仅阻断refUse与锚点覆写，不破坏累积相位)，mHz
p.minSepPhase=0.045;  % 弱区累积相位域分类间距底限，mHz
p.phaseFit=0.14;      % 弱区累积相位域最小拟合残差上限，mHz
p.cancelCmMin=0.25;   % Layer-1共模项主导绝对门限，mHz
p.cancelCmFrac=0.45;  % Layer-1共模项占|j*c|比例门限
p.cancelWMax=0.30;    % Layer-1机械phi2静默绝对门限，mHz
p.cancelWFrac=0.35;   % Layer-1机械phi2静默比例门限
p.triMargin=0.05;     % Layer-2三源正交旁证交叉判别附加余量，mHz
end
