function p=wa84_params()
% 第84号读出设计参数。axis4 是四倍机械角，需外部轴向标定，单位 rad。
p=waReadoutPara();
p.recoverBand=.45; % 触发回落时允许的最大锚点残差 mHz。静态恢复另用 phaseFloor
p.minSplit=0;p.maxSplit=60;p.tau=1.40;
p.inertia=1-exp(-p.N/(p.fs*p.tau)); % 一阶惯性状态一窗内的更新量作有限超前系数
p.commonError=.05; % 相邻两窗独立测量误差之差的设计限，mHz。须单独验证
p.useCommon=1;p.useTrend=1;p.useAge=1;p.useInertia=2; % 0 关，1 固定有限超前，2 仅连续反向物理边沿候选启用
p.dirPolicy=2; % 0 无消隐，1 仅当前窗，2 同时要求上一窗同位置的有效同向证据
p.rateLimit=10e-6; % 低速试验的外部运动上限 rad/s，超出时不承诺角误差界
p.epochWait=136; % 断点后独立短窗填充，其间方向沿用更长的保护
end
