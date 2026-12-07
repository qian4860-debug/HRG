function [held,available,bias,est]=split73_estimate(az4,s3,cal,phase)
% 第73号因果频差观测。az4为四倍驻波角(rad)，s3为归一化双轴正交量。
% 第四参数缺省时走I/Q自估计，提供差相观测时走独立参考。均不接收角速率和物理频差。
a=az4(:);s3=s3(:);n=numel(a);
X=[ones(n,1),cos(a),sin(a),cos(2*a),sin(2*a)];
if nargin<4
    pred=X*cal.s3;den=movsum((pred(:,3)-pred(:,1))/12,[407 0]);
    num=movsum(s3-pred(:,2),[407 0]);ok=abs(den)>=408*cal.min_sensitivity;
    ok(1:min(407,n))=false;est=nan(n,1);est(ok)=50+num(ok)./den(ok);
else
    % 相位差每425帧刷新。只根据已到达的两个端点求斜率，首个斜率前沿用名义50 mHz。
    ix=213:425:n;assert(numel(ix)==numel(phase));
    v=diff(phase(:))*(1700*1000)/(2*pi*425);est=50*ones(n,1);
    for j=2:numel(ix),est(ix(j):min(n,ix(j)+424))=v(j-1);end
end
% 缺测时保持上个可信值仅供积分，连续816帧可信后才允许对外给出方向。
valid=isfinite(est) & est>=44 & est<=56;
index=cummax(valid.*(1:n)');src=[50;est];held=src(index+1);
available=movsum(double(valid),[815 0])==816;
t=(held-50)/6;
w=[t.*(t-1)/2,1-t.^2,t.*(t+1)/2];
bias=sum((X*cal.bias).*w,2);
end
