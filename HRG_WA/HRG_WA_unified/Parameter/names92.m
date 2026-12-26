function [a,args]=names92(p,phase,f,scenario)
% 工装资格来自独立上下行和同步双模态见证，ID 与实载的先验分开。
if nargin<4,scenario="clean";end
args=profile92(f.center,1000*p.splitCal,p.slopeCal,scenario);
a.v92_center=f.center;a.v92_phase=phase;a.v92_scale=f.gain;
a.v92_limit=max(.025,(f.center+6)*.00026+.001);
a.v92_fault=0;
if strcmp(scenario,'packet')
    args=profile92(f.center,1000*p.splitCal,p.slopeCal);
    a.v92_fault=12;
end
for j=1:numel(args),a.(['v92_c' num2str(j)])=args{j};end
for j=1:25,a.(['v92_w' num2str(j)])=f.weights(j,3);end
for j=1:5,a.(['wNom_' num2str(j)])=f.s3Nom(j);end
end
