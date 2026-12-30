function [d,valid,fast,count]=publish96(f,base)
% 后置撤销试验。只允许撤销既有方向，绝不自行授予方向。f 单位 mrad/s。
S=2^22;f=f(:);base=base(:);assert(all(isfinite(f)) && all(ismember(base,[-1,0,1])));
code=min(2^23-1,max(-2^23,round(f*S)));
z=cumsum(code);w=z-[zeros(min(170,numel(z)),1);z(1:end-170)];
assert(max(abs(w))<2^47);
fast=round(w/170);weak=base~=0 & fast.*base<=floor(.004*S);
k=(1:numel(f))';count=min(34,k-cummax(k.*~weak));
d=base.*(count<34);valid=double(d~=0);
assert(all(d==base|d==0));
end
