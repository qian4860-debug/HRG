function a=coeff97(arm,cal,unseen,eqStepQ16)
% #97 独立扫幅奇数 15 阶切比雪夫 Q24 标定与双速热限率配置。
% arm: bit0=AP 限率, bit1=EQ 限率 (默认 3)。
% cal: 0=原同源无标定, 1=新器件未标定, 2=#96 奇数 7 阶旧标定, 3=#97 奇数 15 阶独立扫幅+DAC 阶跃预加重。
% unseen: 0=WA96_sin3pi (与 #96 同物理基准), 1=Unseen_atan_sin4pi (未见非多项式泛化压力测试)。
% eqStepQ16: EQ 限率步长 Q16 (默认 32768 = 0.5 C/frame = 120 帧; 4096 = #96 慢速 1/16 C/frame)。
if nargin<1,arm=3;end
if nargin<2,cal=3;end
if nargin<3,unseen=0;end
if nargin<4,eqStepQ16=32768;end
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
        % #96 奇数 7 阶独立扫幅（保留作直接对照）
        [x,z]=sweep97(id,unseen);
        M7=cos(acos(z)*(1:2:7));
        k(1:4)=round((M7\(x-z))*2^24)/2^24;
    elseif cal==3
        % #97 奇数 15 阶切比雪夫独立电压扫幅（零陀螺/角度/运动真值，零 sin/atan 基函数）
        [x,z]=sweep97(id,unseen);
        M15=cos(acos(z)*degs);
        k=round((M15\(x-z))*2^24)/2^24;
    end
    for j=1:numel(degs)
        a.(sprintf('a97%s%d',id,degs(j)))=k(j);
    end
end
end

function [x,z]=sweep97(id,unseen)
% 独立电压工装：65 点满幅扫压 × 256 次有效读取，仅返回输入参考与受扰 ADC 读数。
v=pipe95(2217);
x=linspace(-0.975,0.975,65)';
sgn=1-2*(id=='B');
s=RandStream('mt19937ar','Seed',97010+double(id)+100*unseen);
y=x + v.p95_inl*cos(3*acos(x)) ...
    + v.p95_spur*(0.9*cos(5*acos(x)) + 0.1*sgn*sin(3*pi*x)) ...
    + double(unseen)*v.p95_spur*(0.35*sgn*sin(4*pi*x) + 0.30*sgn*atan(3*x));
z=mean(round((y + v.p95_noise*randn(s,65,256))*2^19)/2^19,2);
end
