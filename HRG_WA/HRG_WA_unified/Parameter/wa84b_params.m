function p=wa84b_params()
% 第二阶段。共模监视与方向门控在独立函数内，旧版 dirPolicy 不再切换本版方向算法。
p=wa84_params();p=rmfield(p,'dirPolicy');
p.useSmall=1; % 关闭仅用于同轨消融，原有大边沿分支不变
p.smallTrigger=.155; % 参考创新强触发，mHz
p.smallAssist=.10;p.corrob=.15; % 弱触发另需相位或 S3 同向确认
p.smallMargin=.05;p.smallFit=.14; % 两种残差的最小距离差和最佳残差上限，mHz
p.shortBack=.12; % 小异常恢复相对冻结斜率的残差，mHz
end
