function [c,t]=fixed95_rom(p)
% 生成读出窗内四路 Q20 正交系数及整数拍地址。
% Compile-time Q20 integer ROM of four weighted local oscillators.
% Extra endpoint at both sides = zero. In the N=200 schedule: 505..704.
a=afe91(p); n=a.readEnd-a.validStart; assert(n==200 && p.frame==800);
t=(a.validStart+a.latency-1:a.readEnd+a.latency)';
win=(1-cos(2*pi*(0:n-1)'/n)).^2;
ph=2*pi*(t(2:end-1)-a.latency)/n;
c=round(2^20*win.*[cos(5*ph) -sin(5*ph) cos(9*ph) -sin(9*ph)]);
c=[zeros(1,4);c;zeros(1,4)];
assert(max(sum(abs(c),1))*2^19<2^47,'Hann MAC does not fit signed 48 bits');
end
