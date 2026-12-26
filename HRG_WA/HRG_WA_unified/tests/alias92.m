function a=alias92(phi,n,unit,id)
% 参考窗相位折叠的独立计数。unwrap 只用于离线交叉检查。
phi=-phi(:);k=638:425:numel(phi);K=1700e3/(2*pi*425);
d=diff([0;phi]);s=atan2(sin(d),cos(d));u=unwrap(phi);
old=K*angle(exp(1i*(phi(k)-phi(k-425))));target=K*(u(k)-u(k-425));
y=zeros(size(phi));w=0;
for j=1:numel(phi)
    w=w+s(j);if j>425,w=w-s(j-425);end
    y(j)=K*w;
end
a=struct('n',n,'unit',unit,'id',id,'windows',numel(k),'folded',nnz(abs(old-target)>1),...
    'maxOld_mHz',max(abs(old-target)),'maxNew_mHz',max(abs(y(k)-target)),...
    'maxStep_rad',max(abs(s)));
end
