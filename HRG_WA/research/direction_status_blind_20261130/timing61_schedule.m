function [indices,label]=timing61_schedule(s,k,grid)
% 各轨迹以不同帧界起步、反转、回零。整数微弧度每秒保证 ±0.01 mrad/s 也落在精确物理档位上。
q=s.holdout;slot=mod(k-1,11)+1;rep=floor((k-1)/11)+1;assert(k>=1 && rep<=q.repetitions);
families=string(q.families);family=ceil(slot/2);polarity=1-2*(mod(slot,2)==0);if slot==11,polarity=0;end
a=polarity*q.amplitudes_urad_s(family);t=(0:q.frames-1)';rate=zeros(q.frames,1);
edge=q.event_base0(:)'+mod(k*q.event_stride(:)',q.event_modulus(:)');changes=[a -2*a a];
for j=1:3
    if families(family)=="ramp300"
        increments=ceil((t-edge(j)+1)/q.ramp_hold_frames);
        rate=rate+sign(changes(j))*min(abs(changes(j)),max(0,increments)*q.ramp_increment_urad_s);
    else
        rate=rate+changes(j)*(t>=edge(j));
    end
end
[found,indices]=ismember(rate,grid);assert(all(found));
label=struct('seq',k,'rep',rep,'family',families(family),'polarity',polarity,'edges0',edge, ...
    'seeds',q.seeds_base(:)'+k*q.seed_stride(:)');
end
