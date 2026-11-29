function [c,kernels]=timing60_physics(project,beta,offset,s,grid)
% 逐个角速率重新离散化科里奥利状态方程。101 档覆盖 ±0.3 mrad/s，间距 0.006 mrad/s。
% 原生仿真使用逐拍矩阵；MATLAB 快速仿真从相同的物理矩阵构造帧内映射，各自闭合反馈环。
prev=fullfile(project,'research','causal_rate_windows_20261128');addpath(prev,'-end');
c=timing59_setup(project,beta,offset,s.seeds_base(:)',1);
dt=c.Ts*c.frame;assert(abs(dt*s.frame_rate_Hz-1)<1e-12);
c.duration=s.frames*dt;c.neutral_mrad_s=s.neutral_mrad_s;
if nargin<5
    grid=(-s.rate_grid_radius:s.rate_grid_radius)*s.speed_increment_mrad_s;
    assert(abs(grid(end)-s.rate_amplitude_mrad_s)<1e-12);
end
% 额外弱速和专用静止标定可显式指定实际存在的档位。零速一档用于与原公共状态方程核对。
assert(isvector(grid) && all(isfinite(grid)) && all(diff(grid)>0) && nnz(grid==0)==1);
fields={'Ad','Bd','Af','As','pickoff'};
for i=1:numel(grid)
    q=timing56_config(project,16,beta,grid(i),offset,s.seeds_base(:)');
    assert(isequal(q.x0,c.x0) && isequal(q.detect,c.detect) && isequal(q.drive,c.drive));
    for j=1:numel(fields)
        field=fields{j}; mat=q.(field);
        if i==1,c.bank.(field)=zeros(size(mat,1),size(mat,2),numel(grid));end
        c.bank.(field)(:,:,i)=mat;
    end
    if nargout>1
        v=adc55_frame_kernel(q);v.adcDetect=c.detect*c.timingIQ;
        if i==1,kernels=v;else,kernels(i)=v;end %#ok<AGROW>
    end
end
for j=1:numel(fields)
    field=fields{j};assert(isequal(c.bank.(field)(:,:,grid==0),c.level(2).(field)));
end
end
