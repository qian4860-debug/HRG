function a=fc85_coeffs(p,mode)
% 独立标定的电气副本。去除压电驱动力后求驱动级与两个端电压的离散解。
% 容差只作用于估计值，不能把表头运动状态接入抵消链。
z=p;z.b=0;z.cc=p.cc*(1+p.calError);
[~,K]=plant85_coeffs(z,mode);a=struct;
for slot=1:1+2*(mode==3)
    for i=3:5
        for j=3:6
            a.(sprintf('fc%d%d%d',slot,i,j))=K(i,j,slot);
        end
    end
end
end
