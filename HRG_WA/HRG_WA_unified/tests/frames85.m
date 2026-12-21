function r=frames85(out,n)
% 原生慢速输出按整帧记录。零时刻尚无积分窗，不能计入样本。
v=out.yout;r=struct();keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A');
assert(v.numElements==numel(keys));
for i=1:v.numElements
    a=v.getElement(i);y=double(a.Values.Data(:));assert(numel(y)==n+1 && all(isfinite(y)));
    r.(keys{i})=y(2:end);
end
r.t=(1:n)'/1700;
end
