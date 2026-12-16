function r=waFreqSweep(fHz,tempC,useParallel)
% 载波、相邻 50 mHz 和半帧边带，默认 25°C。
if nargin<1||isempty(fHz),fHz=[5950 6799.95 6800 6800.05 7650];end
if nargin<2,tempC=25;end
if nargin<3,useParallel=false;end
r=waParamSweep(fHz,tempC,useParallel);
end
