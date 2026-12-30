function [c0,c]=fixed95_poly(a,w)
% 建图阶段计算目标频率附近的定点相位多项式系数。
% Compile-time Taylor series of Im log(exp(a*(1+x))-exp(i*w)).
% x is relative pole offset. The coefficients are not fitted to test data.
v=exp(a)*a.^(0:10)./factorial(0:10);v(1)=v(1)-exp(1i*w);
c0=round(angle(v(1))*2^24);
z=zeros(1,10);
for n=1:10
    h=1:n-1;
    z(n)=(n*v(n+1)-sum(h.*z(h).*v(n+1-h)))/(n*v(1));
end
c=imag(z);
end
