function T=verify92_direction(dest)
% 合成整段角轨迹。启停和翻转时的延迟与误发全计入，另列每段末秒稳态。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
orig=rng;reset=onCleanup(@()rng(orig));
m='WA92_Direction';assert(~bdIsLoaded(m));load_system(m);guard=onCleanup(@()close_system(m,0));
fs=1700;M=2*fs;rates=[0 10 -10 0 -10 10 10 10 10];n=M*numel(rates);time=(0:n-1)'*(1/fs);
events=["static" "startPos" "reverseNeg" "stop" "startNeg" "reversePos" "angleGap" "blank" "unready"];
r=repelem(rates(:),M);rows={};
for noise=[0 5]
    rng(92017,'twister');a=(cumsum(r)/fs+noise*randn(n,1))*1e-6;
    f=slope(a,136);s=slope(a,816);ready=double((1:n)'>=816);valid=ready;blank=zeros(n,1);
    valid(6*M+(1:17))=0;blank(7*M+(1:425))=1;ready(8*M+1)=0;
    [d,v,sl]=direction92(f,s,ready,valid,blank);
    assert(~any(d(~valid | blank | ~ready)) && all(v==(d~=0)));
    % 各采样前 0.1 拍按零阶保持装载，避免外部时刻浮点舍入导致错取相邻样本。
    loadAt=time;loadAt(2:end)=loadAt(2:end)-0.1/fs;
    input={f,s,ready,valid,blank};ds=Simulink.SimulationData.Dataset;
    % 末端延长一个采样周期，避免仿真器在最后一个时刻将输入补成 0。
    for k=1:5
        x=input{k};ds=ds.addElement(timeseries([x;x(end)],[loadAt;time(end)+1/fs]));
    end
    in=Simulink.SimulationInput(m);in=in.setExternalInput(ds);
    in=in.setModelParameter('StopTime',num2str(time(end),17));
    o=sim(in);y=o.yout;assert(y.numElements==3);
    data=@(k)double(y.getElement(k).Values.Data(:));
    neq=nnz(data(1)~=d)+nnz(data(2)~=v);err=max(abs(data(3)-sl));
    if neq~=0 || err>=1e-10
        error('dir92:failed','%d diff, max %g',neq,err);
    end
    for k=1:numel(rates)
        I=(1:M)+M*(k-1);z=d(I);j=sign(rates(k));late=z(fs+1:end);
        hit=find(z==j,1);if isempty(hit),hit=NaN;end
        if k>=7,assert(~any(z(1:1155)));end
        rows{end+1}=struct('noise_urad',noise,'event',events(k),'omega',rates(k),...
            'first_ms',(hit-1)*1000/fs,'reverse',nnz(z*j<0),'rejectMotion',nnz(z==0 & j~=0),...
            'falseStatic',nnz(z~=0 & j==0),'lateCorrect',nnz(late==j),...
            'discDiff',neq,'maxSlowDiff',err,'samples',M); %#ok<AGROW>
    end
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,'direction92_dynamic.csv'));
end
function r=slope(a,w)
x=(0:w-1)'-(w-1)/2;r=filter(flipud(x)*1700e3/(x'*x),1,a);
end
