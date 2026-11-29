function [c,kernels,grid]=timing61_physics(project,s,beta,offset,phase)
% 复用第60号机电离散化。静止校准只生成零速矩阵，留出组显式包含 ±10、±30、±60 µrad/s。
addpath(fullfile(project,'research','dual_window_blind_20261129'),'-end');
if strcmp(phase,'calibration')
    grid=0; part=s.calibration;
else
    assert(strcmp(phase,'holdout'));part=s.holdout;top=max(part.amplitudes_urad_s);
    grid=unique([-top:part.ramp_increment_urad_s:top,part.amplitudes_urad_s(:)',-part.amplitudes_urad_s(:)']);
end
b=struct('frame_rate_Hz',s.frame_rate_Hz,'neutral_mrad_s',.05,'frames',part.frames,'seeds_base',part.seeds_base);
if nargout>=2
    [c,kernels]=timing60_physics(project,beta,offset,b,grid*.001);
else
    c=timing60_physics(project,beta,offset,b,grid*.001);
end
c.rateGrid_urad_s=grid;
end
