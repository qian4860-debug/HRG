function [c,t]=fixed97_rom(p)
% #97 偶次防互调双音 (h1=6, h2=12 -> 40.8/81.6 kHz) Hann^2 Q20 整数正交查找表。
% 理论依据：偶次双音 (6,12) 对任意阶奇次非线性产生 1*f0 杂散恒为严格数学零 (0.0000 uV)，
% 且间隔 |12-6|=6 不触发 5 阶载波-导频互调 (3*1-(h2-h1) != -1)，彻底根除 +85 C 10 Hz 拍频。
a=afe91(p); n=a.readEnd-a.validStart; assert(n==200 && p.frame==800);
t=(a.validStart+a.latency-1:a.readEnd+a.latency)';
win=(1-cos(2*pi*(0:n-1)'/n)).^2;
ph=2*pi*(t(2:end-1)-a.latency)/n;
c=round(2^20*win.*[cos(6*ph) -sin(6*ph) cos(12*ph) -sin(12*ph)]);
c=[zeros(1,4);c;zeros(1,4)];
assert(max(sum(abs(c),1))*2^19<2^47,'Hann MAC does not fit signed 48 bits');
end
