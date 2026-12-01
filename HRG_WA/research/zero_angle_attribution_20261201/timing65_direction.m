function [numeric,baseline,candidate,bias,support]=timing65_direction(rates,ready,az4,table,D,Z)
% 输入三窗的速率与实时测得的四倍角。主数值口取原有 240 ms 速率，查表只进入候选方向支路。
% 超出训练角域时，候选方向输出 0。在线函数无初角设置、转速真值或噪声模式输入。
[numeric,baseline]=timing62_release(rates,ready,D,Z);
phase=atan2(sin(az4-table.ref_rad),cos(az4-table.ref_rad));
support=isfinite(phase) & phase>=table.knots_rad(1) & phase<=table.knots_rad(end);
bias=interp1(table.knots_rad,table.residual_mrad_s,phase,'linear',NaN);
[~,candidate]=timing62_release(rates-bias,ready & support,D,Z);
end
