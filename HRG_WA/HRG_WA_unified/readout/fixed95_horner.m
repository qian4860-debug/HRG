function y=fixed95_horner(o,x,c)
% 逐项乘加并将相对极点自变量按 Q22 缩放。
% Evaluate Q22-relative pole against signed Q coefficients (constant omitted).
assert(all(abs(c)<2^23));
y=c(end);
for k=numel(c)-1:-1:1
    y=o.add(c(k),o.shift(o.mul(y,x),22));
end
end
