function out=wa82_sim(varargin)
% 保持原有调用方式。仅在仿真完成后把独立日志组合成兼容历史评分器的离线表。
out=wa82_collect(sim(varargin{:}));
end
