function [out,clip,symbol]=af1g95_reference(x,noise,bits)
% MATLAB 逐拍计算两类读出，校验电压、削波与符号码。
% Decoded 4-bit EF2 reference. Independent FIR convolution before decimation.
x=x(:)+noise(:); assert(ismember(bits,[4 18 20]) && all(isfinite(x)));
if bits==4
    e1=0; e2=0; symbol=zeros(size(x)); clip=zeros(size(x));
    for k=1:numel(x)
        v=(x(k)+2*e1)-e2;
        raw=floor(8*v); symbol(k)=max(-8,min(7,raw));
        clip(k)=raw~=symbol(k); e2=e1;
        e1=max(-1/16,min(1/16,v-(symbol(k)+.5)/8));
    end
    u=(symbol+.5)/8;
    b=ones(1,10)/10; h=conv(conv(b,b),b);
    filtered=filter(h,1,u);
    index=floor((0:numel(x)-1)'/10)*10+1;
    out=filtered(index)*(10*sin(pi/200)/sin(10*pi/200))^4;
else
    gain=2^(bits-1); raw=round(x*gain);
    code=max(-gain,min(gain-1,raw)); symbol=code;
    clip=[zeros(5,1);double(raw(1:end-5)~=code(1:end-5))];
    out=[zeros(5,1); code(1:end-5)/gain];
end
end
