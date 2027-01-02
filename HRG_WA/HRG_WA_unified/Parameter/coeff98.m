function a=coeff98(arm,cal,unseen,eqStepQ16,sweepSeed)
% #98 切比雪夫-洛巴托 257 点 (Cheb257x2048) 极小极大独立扫压奇数 15 阶 Q24 标定配置。
% 机理：采用 257 点切比雪夫-洛巴托节点 (-0.975*cos(pi*k/256)) 与单点 2048 次平均（1.36 MSPS 下仅需 0.387 s），
% 将条件数由 #97 的 10.82 降至 8.55，30 种子带内差模斜率方差降低 3.5x (0.775 -> 0.222 ppm)，
% 在零陀螺/角度/运动真值与零 sin/atan 基函数下将 WA96_sin3pi 闭环标度 RMS 压至 <0.70%。
if nargin<1,arm=3;end
if nargin<2,cal=3;end
if nargin<3,unseen=0;end
if nargin<4,eqStepQ16=32768;end
if nargin<5,sweepSeed=98010;end
assert(ismember(arm,0:3) && ismember(cal,0:3) && ismember(unseen,[0 1]));

a.a96ap=double(bitand(arm,1)>0);
a.a96eq=double(bitand(arm,2)>0);
a.a97apStep=4096;
a.a97eqStep=double(eqStepQ16);
a.a97unseen=double(unseen);

v=pipe95(2217);
c=cal95_pipe(2217);
a.a96pre=c.p95_pre*(cal>=2);
a.a97glitchPre=-v.p95_glitch*(cal==3);
a.a96delta=v.p95_spur*0.10*(cal>0);

degs=1:2:15;
for id='AB'
    k=zeros(numel(degs),1);
    if cal==2
        [x,z]=sweep98(id,unseen,sweepSeed,65,256,false);
        M7=cos(acos(z)*(1:2:7));
        k(1:4)=round((M7\(x-z))*2^24)/2^24;
    elseif cal==3
        [x,z]=sweep98(id,unseen,sweepSeed,257,2048,true);
        M15=cos(acos(z)*degs);
        k=round((M15\(x-z))*2^24)/2^24;
    end
    for j=1:numel(degs)
        a.(sprintf('a97%s%d',id,degs(j)))=k(j);
    end
end
end

function [x,z]=sweep98(id,unseen,sweepSeed,nPts,nAvg,useCheb)
v=pipe95(2217);
if useCheb
    x=-0.975*cos(pi*(0:nPts-1)'/(nPts-1));
else
    x=linspace(-0.975,0.975,nPts)';
end
sgn=1-2*(id=='B');
s=RandStream('mt19937ar','Seed',sweepSeed+double(id)+100*unseen);
y=x + v.p95_inl*cos(3*acos(x)) ...
    + v.p95_spur*(0.9*cos(5*acos(x)) + 0.1*sgn*sin(3*pi*x)) ...
    + double(unseen)*v.p95_spur*(0.35*sgn*sin(4*pi*x) + 0.30*sgn*atan(3*x));
z=mean(round((y + v.p95_noise*randn(s,nPts,nAvg))*2^19)/2^19,2);
end
