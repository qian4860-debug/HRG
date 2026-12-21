function T=aperture86cm(dest)
% 只测健康输入的容差，不参与调参。每包两次采样，共享相位误差和独立量化误差分开。
% 分别扫描探针相对时间错位和两相相位噪声相关性。验收前须由实测时钟和噪声替换假设。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if ~isfolder(dest),mkdir(dest);end
r=RandStream('mt19937ar','Seed',86315);n=10000;header=ones(n,1);
pilot=pilot86cm_code(header);w=2*pi*.25/1000;
err=@()diff(11e-6*randn(r,n+1,1))/w;
base=err();ep=err();em=err();side=err();sig=200;rate=-8.5;
p=.0003*randn(r,n,1);m=.0003*randn(r,n,1);
rows={};
for rho=[1 .99 .95 0]
    for lag=[0 1/5440000 1/6800 1/3400 1/1700]
        a=sig+sqrt(rho)*base+sqrt(1-rho)*ep+p+pilot;
        b=sig+sqrt(rho)*base+sqrt(1-rho)*em+m-pilot+lag*rate;
        q=monitor86cm_matlab(.001*round(a*1000),.001*round(b*1000),sig+side,pilot,header,true);
        rows{end+1}=struct('rho',rho,'lag_us',lag*1e6,'N',n,'probe',nnz(q.reason==1),...
            'witness',nnz(q.reason==2),'recovery',nnz(q.reason==3),'valid',nnz(q.valid)); %#ok<AGROW>
    end
end
T=struct2table(vertcat(rows{:}));disp(T);
writetable(T,fullfile(dest,'aperture86.csv'));
end
