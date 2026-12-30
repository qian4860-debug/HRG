function [code,carry,peak] = fixed95_dac(u,gate,bits,mode,npts)
% 按门控、位宽和整形模式算 DAC 物理码及余量，记录整数乘加峰值。
% Signed Q24 V -> signed DAC integer code. Integer error state Q22 LSB.
% Products and sums are held exactly in 48-bit range, no wrapped integers.
S=2^22; coef=round(2*cos(2*pi/npts)*S);
N=numel(u); code=zeros(N,1); carry=code; r1=0;r2=0;peak=0;
assert(any(bits==[14 16 20])&&any(mode==[0 1 2]));
v=min(2^23-1,max(-2^23,round(u(:)*2^24)));
lo=-2^(bits-1);hi=-lo-1;
for k=1:N
    if gate(k)>=0.5
        raw=v(k)*2^(bits-2);   % Q24 -> Q22, times 2^bits
        req=min(hi*S,max(lo*S,raw));
        if mode==2
            peak=max(peak,abs(coef*r1));
            req=req+round(coef*r1/S)-r2; r2=r1;
        elseif mode==1
            req=req+r1;
        end
        peak=max(peak,abs(req));
        code(k)=min(hi,max(lo,round(req/S)));
        cap=[0 .5 1.5]; r1=min(S*cap(mode+1),max(-S*cap(mode+1),req-code(k)*S));
    end
    carry(k)=r1/S;
end
assert(peak<2^47 && all(abs(carry)<2));
end
