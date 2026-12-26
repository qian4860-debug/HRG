function [out,bias,A,H,z]=bias92(r,phase,f,stage)
% 第92号。phase 为前导量化测相 mrad，运行时仅用已观测的六个通道和热预测值。
% 0 冻结、1 静态、2 温变、3 温变及相移、4 另加运动标度。H 仅为离线标定诊断。
if nargin<4,stage=4;end
p=carrier85_params();p.splitHz=f.split;
z=f.base;[A,bias]=bias90(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK,z.coeff,z.gain,z.r2phi,p);
a=r.az;h=[ones(size(a)) cos(a) sin(a) cos(2*a) sin(2*a)];
d=.5*(r.predC-r.temp86);q=phase/.2;
H=[h d.*h (d.*d).*h q*h (q*d).*h];
z=zeros(size(A));out=A;
if stage>0
    k=f.weights(:,min(stage,3));
    for j=1:25,z=z+k(j)*H(:,j);end
    out=A-cumsum(z*(1e-6/1700));
    if stage==4,out=out*(1/f.gain);end
end
end
