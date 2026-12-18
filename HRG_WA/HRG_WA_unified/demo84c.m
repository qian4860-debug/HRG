function report=demo84c(withNative,project)
% 第84号第三阶段，无大波形缓存的合成示例。在弱观测轴上比较同报文真频差、相位异常与独立采样计数卡死。
% 原始相位由已知恒定频偏和 158 帧脉冲积分模拟。仅用于验证分类与接口，不评价导航角精度。
root=fileparts(mfilename('fullpath'));
if nargin<1,withNative=true;end
if nargin<2,project=fileparts(root);end
old=path;cleanup=onCleanup(@()path(old)); %#ok<NASGU>
for f={'readout','tests','fixtures','Parameter'},addpath(fullfile(root,f{1}));end
p=wa84c_params();[s,k]=analytic84(project,p,50);
n=numel(s.az);tick=(0:n-1)';width=158;amplitude=1.25;entry=k(10);exitFrame=k(11);
first=s.refT0(entry)+83;delta=amplitude*double(tick>=first & tick<first+width);
s.fRef(entry:exitFrame-1)=50+amplitude*width/p.N;
realPulse=s;
phase=[0;cumsum(50+delta(1:end-1)-2*200)]*(2*pi/(p.fs*1000));
realPulse.phi2=atan2(sin(phase),cos(phase));
basis=[1 cos(p.axis4) sin(p.axis4) cos(2*p.axis4) sin(2*p.axis4)];
realPulse.s3=s.s3+delta*(basis*(s.cal.s3(:,3)-s.cal.s3(:,1))/12);
realPulse=probe84c(realPulse);s=probe84c(s);frozen=s;
% 采样计数器第九包起冻结，主参考时标继续递增。
frozen.cmCount(k(9:end))=frozen.cmCount(k(8));
samples={realPulse,s,frozen};names=["物理短脉冲","参考相位异常","辅助计数冻结"];values=zeros(3,7);
for i=1:3
    v=samples{i};a=run84c_case(v,p);b=run84_case(v,wa84_params());
    assert(~b.edge(entry) && a.smallEdge(entry) && a.smallEdge(exitFrame));
    target=[1 -1 0];assert(all(a.code([entry exitFrame])==target(i)));
    assert(a.allowed(entry)==(i==1) && a.allowed(exitFrame));
    assert(a.cmReason(entry)==7*(i==3));
    if withNative
        o=run84c_case(v,p,'native');
        for f=fieldnames(a)'
            key=f{1};assert(max(abs(o.(key)-double(a.(key))))<1e-7,key);
        end
    end
    values(i,:)=[v.fRef(entry),b.edge(entry),a.code(entry),a.code(exitFrame),a.cmReason(entry),a.allowed(entry),a.allowed(exitFrame)];
end
report=array2table(values,'VariableNames',{'ref_mHz','oldEdge','riseCode','fallCode','alarm','allowRise','allowReturn'},...
    'RowNames',cellstr(names));disp(report);
end
