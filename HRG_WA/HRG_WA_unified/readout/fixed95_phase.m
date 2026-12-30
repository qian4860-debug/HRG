function theta=fixed95_phase(o,i,q)
% 矢量模式 CORDIC 求取四象限相位，累加器保留 Q24 弧度。
% Vectoring CORDIC. Q23 inputs, Q29 guard bits, Q24 angle accumulator.
neg=o.ge(-1,i);
x=o.mul(64,o.sel(neg,o.sub(0,i),i));y=o.mul(64,o.sel(neg,o.sub(0,q),q));
z=o.sel(neg,o.sel(o.ge(q,0),round(pi*2^24),-round(pi*2^24)),0);
for k=0:24
    d=o.sel(o.ge(y,0),1,-1);
    if k<24
    xNew=o.add(x,o.mul(d,o.shift(y,k)));
    y=o.sub(y,o.mul(d,o.shift(x,k)));
    end
    z=o.add(z,o.mul(d,round(atan(2^-k)*2^24))); x=xNew;
end
theta=z;
end
