function T=holdout96(dest)
% 扫幅拟合使用 65 个点，本表为完全错开的 256 个电压中点。
% 只衡量静态转换曲线。无动态建立误差、无 DAC、无随机噪声。
v=pipe95(2217);x=-.975+1.95*((0:255)'+.5)/256;
assert(min(abs(x-linspace(-.975,.975,65)),[],'all')>1e-5);
rows={};
for id='AB'
 signAxis=1-2*(id=='B');
 y=x+v.p95_inl*cos(3*acos(x))+v.p95_spur*(.9*cos(5*acos(x))+.1*signAxis*sin(3*pi*x));
 z=round(y*2^19)/2^19;
 for cal=1:3
    a=coeff96(3,cal);k=arrayfun(@(j)a.(sprintf('a96%s%d',id,j)),1:2:7)';
    e=1e6*(z+round((cos(acos(z)*(1:2:7))*k)*2^24)/2^24-x);
    rows{end+1}=struct('axis',string(id),'cal',cal,'count',numel(e),'rms_uV',sqrt(mean(e.^2)),...
      'peak_uV',max(abs(e)),'T1',k(1),'T3',k(2),'T5',k(3),'T7',k(4));
 end
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,'holdout96.csv'));
end
