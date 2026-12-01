function [c,K]=timing65_setup(project,s,beta,split,speed,seeds)
% 构建指定真实角速度、初角和频差的表头，沿用第62号 5.44 MS/s 采样、模拟增益与独立时序标定。
addpath(fullfile(project,'research','causal_rate_windows_20261128'), ...
    fullfile(project,'research','matched_direction_windows_20261130'),'-end');
base=timing59_setup(project,beta,s.offset_16(:)',seeds,1);
c=timing56_config(project,16,beta,speed,s.offset_16(:)',seeds,split);
for field={'timingIQ','refOK','delayEstimate_s','splitCalibration','neutral_mrad_s','fit80','fit240'}
    name=field{1};if isfield(base,name),c.(name)=base.(name);end
end
c.neutral_mrad_s=.05;c.firstSamplePickoff=c.pickoff;c.logDecimation=256;
dt=c.Ts*c.frame;assert(abs(dt*s.frame_rate_Hz-1)<1e-12);
c.duration=s.frames*dt;c.windowFrames=round(s.windows_s(:)'/dt);
u=(0:c.windowFrames(3)-1)-(c.windowFrames(3)-1)/2;c.fit480=1000*u/(dt*(u*u'));
c.biasWeights=c.splitCalibration(:,1+double(split~=0));
if split==.05 && speed==0
    assert(isequal(c.As,base.As) && isequal(c.pickoff,base.pickoff) && isequal(c.x0,base.x0));
elseif split==0 && speed==0
    assert(norm(c.As-base.As,'fro')>0,'真实零频差应改变机电矩阵。');
end
if nargout>1,K=adc55_frame_kernel(c);K.adcDetect=c.detect*c.timingIQ;end
end
