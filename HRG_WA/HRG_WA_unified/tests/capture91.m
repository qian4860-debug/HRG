function r=capture91(y,n)
names=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86 predC active');
v=y.yout;assert(ismember(v.numElements,[28 30 60]));
r=struct('t',(0:n)'/1700);
for k=1:min(30,v.numElements)
    data=double(v.getElement(k).Values.Data(:));
    assert(numel(data)==n+1 && all(isfinite(data)));
    r.(names{k})=data;
end
end
