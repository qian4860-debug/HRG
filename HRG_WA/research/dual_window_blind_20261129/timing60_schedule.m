function [index,meta]=timing60_schedule(s,k)
% 生成物理表头的角速率输入。边沿按零基帧号给定，只写入对象和离线解盲键。
assert(isscalar(k) && k==fix(k) && k>=1 && k<=7*s.repeats);
which=mod(k-1,7)+1; families=["step","step","ramp","ramp","low_step","low_step","zero"];
signs=[1 -1 1 -1 1 -1 0]; family=families(which); polarity=signs(which);
e=s.event_base_frames_0(:)'+mod(k*s.event_stride_frames(:)',s.event_modulus_frames(:)');
amp=s.rate_grid_radius;if family=="low_step",amp=round(s.low_amplitude_mrad_s/s.speed_increment_mrad_s);end
target=zeros(s.frames,1);target(e(1)+1:e(2))=polarity*amp;target(e(2)+1:e(3))=-polarity*amp;
if family=="ramp"
    pos=0;
    for f=1:numel(target)
        pos=pos+sign(target(f)-pos);target(f)=pos;
    end
end
index=target+s.rate_grid_radius+1;
meta=struct('sequence',k,'rep',floor((k-1)/7)+1,'family',family,'polarity',polarity, ...
    'event_frame0',e,'seeds',s.seeds_base(:)'+k*s.seeds_stride(:)');
end
