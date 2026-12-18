function p=wa84c_params()
% 第84号第三阶段。425 帧端点差分去相关、隔离外推限幅与自适应方向恢复。
p=wa84b_params();
p.smooth4=.125; % 四抽头参考创新，mHz
p.floor4=.045; % 必须同时有同极性本拍变化，mHz
p.maxCoast=.060; % 小事件隔离期间斜率累计外推的双边限幅，mHz
p.earlyDir=1; % 仅证据充分的短脉冲允许先于 425 帧恢复方向
end
