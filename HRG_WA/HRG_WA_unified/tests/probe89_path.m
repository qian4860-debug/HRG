function [cv,y,clip]=probe89_path(i,noise,fc,g,d,extra)
% 与 loop8788 的单极点、轨限、ADC16 和标志同拍延迟一致。extra 仅为负对照。
a=afeConvPara();pole=exp(-2*pi*fc/a.fs);
cv=filter(1,[1 -pole],i*(1-pole)*a.Rcv*g);
if extra>0
    b=exp(-2*pi*extra/a.fs);
    cv=filter(1,[1 -b],cv*(1-b));
end
cv=max(-a.rail,min(a.rail,cv));
raw=round(32768*(cv+noise));code=min(32767,max(-32768,raw));
y=[zeros(d,1);code(1:end-d)/32768];
clip=[false(d,1);code(1:end-d)~=raw(1:end-d)];
end
