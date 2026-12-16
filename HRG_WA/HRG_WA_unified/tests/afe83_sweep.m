function r=afe83_sweep(root)
% 对实际 R2025a AFE 子图进行串行扫频与温扫。PSD 和 Allan 使用有解析解的合成信号。
if nargin<1,root=fileparts(fileparts(mfilename('fullpath')));end
prev=path;cleanup=onCleanup(@()path(prev));addpath(fullfile(root,'tools'));
r=struct('release',version('-release'),'model','Piezo_CV_AFE','execution','serial');
r.frequency=waFreqSweep();r.temperature=waTempSweep();
r.max_relative_transfer_error=max([[r.frequency.relative_error] [r.temperature.relative_error]]);
assert(r.max_relative_transfer_error<1e-10);
assert(all(diff([r.frequency.phase_deg])<0)&&all(diff([r.temperature.phase_deg])<0));
r.phase_shift_at_plus_50mHz_deg=r.frequency(4).phase_deg-r.frequency(3).phase_deg;
r.phase_shift_at_85C_deg=r.temperature(3).phase_deg-r.temperature(2).phase_deg;
fs=1024;n=(0:4095)';x=3*sin(2*pi*64*n/fs);
[f,z]=waNoisePSD(x,fs,512);[~,i]=max(z);r.synthetic_peak_Hz=f(i);
r.synthetic_power=sum(z)*(f(2)-f(1));
assert(r.synthetic_peak_Hz==64&&abs(r.synthetic_power-4.5)<1e-11);
m=[1;2;8;64;1024];[tau,av,ad,count]=waAllanVar(3*n/fs,fs,m);
assert(isequal(count,numel(n)-2*m+1));assert(max(abs(av-4.5*tau.^2))<1e-12);
r.synthetic_max_adev_error=max(abs(ad-3*tau/sqrt(2)));assert(r.synthetic_max_adev_error<1e-12);
r.passed=true;disp(r);
f=fopen(fullfile(root,'tests','afe83_sweep_results.json'),'w','n','UTF-8');assert(f>=0);
fprintf(f,'%s\n',jsonencode(r,'PrettyPrint',true));fclose(f);
end
