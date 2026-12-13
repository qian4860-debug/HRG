function [out,c]=w7_sim(c,saveArtifacts)
% 仅在仿真结束后按旧评分器列号读取已分离的标量记录。
if nargin<1,c=w7_config();end
if nargin<2,saveArtifacts=false;end
c.maxLogPoints=ceil(c.duration*c.fsPlant)+1;
name=w7_build(c,saveArtifacts);c=w7_setup(c);
out=wl82_sim(name,'StopTime',num2str(c.duration,17));
end
