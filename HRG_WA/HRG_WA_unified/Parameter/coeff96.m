function a=coeff96(arm,cal)
% arm 的低两位分别启用全通和均衡的受限跟踪，cal 选传递链。
% 0 同源原始，1 新器件未校，2 沿用旧标定，3 单独扫幅拟合。
assert(ismember(arm,0:3) && ismember(cal,0:3));
a.a96ap=double(bitand(arm,1)>0);a.a96eq=double(bitand(arm,2)>0);
v=pipe95(2217);c=cal95_pipe(2217);a.a96pre=c.p95_pre*(cal>=2);
a.a96delta=v.p95_spur*.10*(cal>0);
for id='AB'
    k=zeros(4,1);
    if cal==2
        k=[0;c.p95_trim3;c.p95_trim5;0];
    elseif cal==3
        % 台架只交付受扰读数和输入参考，不访问表头或运动真值。
        [x,z]=sweep96(id);M=cos(acos(z)*(1:2:7));k=round((M\(x-z))*2^24)/2^24;
    end
    for j=1:4,a.(sprintf('a96%s%d',id,2*j-1))=k(j);end
end
end
function [x,z]=sweep96(id)
% 独立工装固定电压格点和随机源。系数族不含实际注入的正弦项。
v=pipe95(2217);x=linspace(-.975,.975,65)';signAxis=1-2*(id=='B');
s=RandStream('mt19937ar','Seed',96010+double(id));
y=x+v.p95_inl*cos(3*acos(x))+v.p95_spur*(.9*cos(5*acos(x))+.1*signAxis*sin(3*pi*x));
z=mean(round((y+v.p95_noise*randn(s,65,256))*2^19)/2^19,2);
end
