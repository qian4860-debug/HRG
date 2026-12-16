function [fHz,psd]=waNoisePSD(x,fs,nwin)
% 单边 Welch 功率谱密度。移除均值，周期 Hann 窗，半窗重叠，单位为输入单位²/Hz。
validateattributes(x,{'numeric'},{'real','finite','vector','nonempty'});
validateattributes(fs,{'numeric'},{'positive','scalar','real','finite'});
if nargin<3,nwin=2^floor(log2(min(numel(x),4096)));end
validateattributes(nwin,{'numeric'},{'integer','scalar','even','>=',4,'<=',numel(x)});
x=double(x(:));x=x-mean(x);
w=.5-.5*cos(2*pi*(0:nwin-1)'/nwin);
starts=1:nwin/2:numel(x)-nwin+1;
psd=zeros(nwin/2+1,1);
for k=starts
    z=fft(x(k:k+nwin-1).*w);
    psd=psd+abs(z(1:nwin/2+1)).^2;
end
psd=psd/(numel(starts)*fs*sum(w.^2));psd(2:end-1)=2*psd(2:end-1);
fHz=(0:nwin/2)'*(fs/nwin);
end
