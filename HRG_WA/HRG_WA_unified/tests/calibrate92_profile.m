function T=calibrate92_profile(dest)
% 检定试验。衰减包络与在线载波分开，冻结第91号表，并对另一组独立测量做交叉复核。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if ~isfolder(dest),mkdir(dest);end
saved=rng;done=onCleanup(@()rng(saved));
tab=readtable(fullfile(fileparts(which('ring91')),'ring91.csv'));
rows={};points={};
for tag=[50 100]
    row=tab.seed==9100 & tab.split_mHz==tag & abs(tab.slope+.17)<1e-8;
    assert(nnz(row)==1);loaded=tab.estSplit_mHz(row);slope=tab.estSlope(row);
    for seed=9200:9211
        for test=["clean" "order" "leak" "witness" "slope" "hold" "stale" "axis" "allCommon"]
            [samples,physical]=observe(tag,seed,test);
            z=estimate(samples);
            fresh=double(test~="stale");
            [ok,reason]=qual92_ref(tag,loaded,slope,z.F,z.R,z.W,z.leak,z.slope,z.hold,fresh);
            % 基准为第91号的档位门，另列仅凭顺序均值或者去掉交叉见证会得到的结论。
            rows{end+1}=struct('nominal',tag,'seed',seed,'scenario',test,'loaded',loaded,...
                'loadedSlope',slope,'forward',z.F,'reverse',z.R,'witness',z.W,'axisLeak',z.leak,...
                'slopeCheck',z.slope,'hold_mHz',z.hold,'fresh',fresh,'ok',ok,'reason',reason,...
                'physicalSplit',physical,'forwardErr',z.F-physical,'meanErr',.5*(z.F+z.R)-physical,...
                'witnessErr',z.W-physical,'meanOnly',double(abs(.5*(z.F+z.R)-loaded)<=.01),...
                'withoutWitness',double(bitand(uint16(reason),uint16(247))==0)); %#ok<AGROW>
            for k=1:numel(samples.temp)
                points{end+1}=struct('nominal',tag,'seed',seed,'scenario',test,'train',double(samples.train(k)),...
                    'meter_C',samples.temp(k),'F_mHz',z.f(k),'R_mHz',z.r(k),'W_mHz',z.w(k),...
                    'residualCommon_mHz',z.resid(k),'leak',z.ratio(k)); %#ok<AGROW>
            end
        end
    end
end
T=struct2table([rows{:}]);P=struct2table([points{:}]);
assert(height(T)==216 && height(P)==1296 && all(isfinite(T.forward+T.reverse+T.witness)));
writetable(T,fullfile(dest,'profile92_table.csv'));writetable(P,fullfile(dest,'profile92_points.csv'));
assert(all(T.ok==(T.scenario=="clean" | T.scenario=="allCommon")));
assert(all(abs(T.meanErr(T.scenario=="order"))<.01));
assert(all(abs(T.meanErr(T.scenario=="allCommon"))>3.99));
end

function [s,actual]=observe(tag,seed,test)
% AB、BA 依次激励选轴。另行执行双轴同步读出，两路本振扰动同相。
% 附加正交读出通道独立拾取选轴状态下的邻模响应，假设其相对增益已校准。
rng(seed+tag*100,'twister');T=[-40;85;-20;0;25;55];N=numel(T);
s.train=(1:N)'<=2;s.temp=T+.002*randn(N,1);
s.time=(0:3399)'/1700;t=s.time;
a=.25*exp(-pi*6800*t/30000);sig=11e-6;
actual=tag-4*(test=="allCommon");bias=.004*(test=="allCommon");
slope=-.17+.03*(test=="slope");leak=.01*(test=="leak");
s.main=cell(N,1);s.cross=cell(N,1);s.sync=cell(N,1);
% 记录列固定为先 A、后 B、先 B、后 A。二次共模暗漂按测量先后而非按轴施加。
for k=1:N
    common=.2+slope*(T(k)-25)+.006*(test=="hold" && ~s.train(k));
    drift=.004*(test=="order")*[0 1 0 1];
    axis=[-1 1 1 -1];
    % 轴偏 .03 mHz 仅污染选轴测量，同步通道另用独立仪器。
    half=.5*(actual/1000+bias+.00003*(test=="axis"));
    f=common+drift+axis*half;other=common+drift-axis*half;
    ph=2*pi*rand(1,4);
    waves=a.*exp(1i*(ph+2*pi*t*f));neighbour=a.*exp(1i*(ph+2*pi*t*other));
    noise=@(m)sig*(randn(numel(t),m)+1i*randn(numel(t),m));
    s.main{k}=waves+leak*neighbour+noise(4);
    s.cross{k}=leak*neighbour+noise(4);
    % 同时测量时，2 mHz 的共模扰动在两轴相位差中消除。
    delta=actual/1000+bias+.004*(test=="witness");
    fw=common+.002+[-1 1]*(delta/2);
    s.sync{k}=a.*exp(1i*(2*pi*rand(1,2)+2*pi*t*fw))+noise(2);
end
end

function z=estimate(s)
% 估计器只读取所测复序列、时刻、温度计和训练索引，没有被测件标签或标定真值。
train=s.train;N=numel(train);t=s.time;
f=zeros(N,4);w=zeros(N,1);ratio=zeros(N,1);
for k=1:N
    for j=1:4
        v=s.main{k}(:,j);f(k,j)=fitphase(t,v,abs(v).^2);
    end
    ratio(k)=max(sqrt(sum(abs(s.cross{k}).^2)./sum(abs(s.main{k}).^2)));
    sync=s.sync{k};p=conj(sync(:,1)).*sync(:,2);w(k)=1000*fitphase(t,p,abs(p));
end
z.f=1000*(f(:,2)-f(:,1));z.r=1000*(f(:,3)-f(:,4));z.w=w;z.ratio=ratio;
z.F=mean(z.f(train));z.R=mean(z.r(train));z.W=mean(w(train));z.leak=max(ratio);
cm=mean(f,2);x=[ones(N,1) s.temp-25];b=x(train,:)\cm(train);
z.slope=b(2);z.resid=1000*(x*b-cm);z.hold=max(abs(z.resid(~train)));
end

function out=fitphase(t,v,w)
c=t-sum(t.*w)/sum(w);
out=sum(c.*w.*unwrap(angle(v)))/(2*pi*sum(c.*c.*w));
end
