function model=three_angle_lift_native_build(c,L,folder,source)
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
% 每份原图已有本模式闭环，更新提升矩阵和控制参数。source 仅保留位置兼容。
model=['hrg_lift_' c.mode];
wa82_parameters(model,folder,struct('c',c,'L',L));
end
