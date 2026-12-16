function [s,k]=analytic84(project,p,scenario)
% 小信号教学序列。独立的物理频差、共模频移和参考异常只用于生成传感器输入。
% 真实突变、相位阶跃、共模混淆产生完全相同的参考报文。最后一段模拟连续两包故障。
if nargin<3,scenario='events';end
N=p.N;lag=20;fs=p.fs;n=20*N;t=(0:n-1)';z=zeros(n,1);
s.cal=jsondecode(fileread(fullfile(project,'research','prl_serial_soc_20261208','timing76_fit.json')));
c=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
s.cal.zThr=c.D(2);s.cal.dThr=c.Z(2,1);
a=p.axis4; s.az=z+a;s.rawAng=z;s.refValidIn=z+1;s.sourceStatus=z+1;
s.refStrobe=z;s.refSeq=z;s.refT0=z;s.refT1=z;
q=(1:floor((n-p.origin-lag-1)/N))';e=p.origin+q*N;k=e+lag+1;
s.refStrobe(k)=1;s.refSeq(k)=q;s.refT1(k)=e;s.refT0(k)=e-N;
if isnumeric(scenario)
    % 全域检查只考核张量投影和角度标定门控，不外推 S3 结点。
    s.fRef=z+scenario;df=s.fRef;cm=z+200;
else
    s.fRef=z+50;s.fRef(k([4 8 12 16 17]))=51.5;
    df=50+1.5*double(t>=e(3) & t<e(4));
    cm=200-.75*double(t>=e(11) & t<e(12));
end
s.df0True_mHz=cm;
x=[0;cumsum(df(1:end-1)-2*cm(1:end-1))]*(2*pi/(1000*fs));
s.phi2=atan2(sin(x),cos(x));
basis=[1 cos(a) sin(a) cos(2*a) sin(2*a)];
fit=s.cal.s3; slope=basis*(fit(:,3)-fit(:,1))/12;
s.s3=basis*fit(:,2)+slope*(max(44,min(56,df))-50);
s=add84_common(s,struct('origin',p.origin));
end
