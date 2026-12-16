function result=demo83(withNative,project)
% 不需 MAT 缓存的教学例。用三个间隔相同的事件展示条件可辨识性，不能代替物理配对证据。
% 在 HRG_WA_unified 目录执行 demo83，或用 demo83(false) 只运行 MATLAB。
root=fileparts(mfilename('fullpath'));
if nargin<1,withNative=true;end
if nargin<2,project=fileparts(root);end
prior=path;restore=onCleanup(@()path(prior)); %#ok<NASGU>
addpath(fullfile(root,'Parameter'),fullfile(root,'tests'),fullfile(root,'readout'));
p=waReadoutPara();p.origin=137;N=p.N;lag=20;
n=15*N;tick=(0:n-1)'; init=zeros(n,1); start=p.origin+N*[3 7 11];
s.cal=jsondecode(fileread(fullfile(project,'research','prl_serial_soc_20261208','timing76_fit.json')));
c=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
s.cal.zThr=c.D(2);s.cal.dThr=c.Z(2,1);
% 置于 S3 灵敏度接近零的投影轴。参考三次记录相同，只有第一次真正改变模态频差。
s.az=p.axis4+init; s.rawAng=init; s.fRef=50+init; s.refValidIn=ones(n,1);
s.sourceStatus=ones(n,1);s.refStrobe=init;s.refSeq=init;s.refT0=init;s.refT1=init;
for q=1:floor((n-1-p.origin-lag)/N)
    t=p.origin+q*N;i=t+lag+1;s.refStrobe(i)=1;s.refSeq(i)=q;
    s.refT0(i)=t-N;s.refT1(i)=t;s.fRef(i)=50+1.5*ismember(t-N,start);
end
trueChange=1.5*double(tick>=start(1) & tick<start(1)+N);
common=-.75*double(tick>=start(3) & tick<start(3)+N);
w=50+trueChange-2*(200+common);
x=[0;cumsum(w(1:end-1))]*2*pi/(p.fs*1000);s.phi2=atan2(sin(x),cos(x));
a=p.axis4; terms=[1 cos(a) sin(a) cos(2*a) sin(2*a)];
fit=s.cal.s3; nominal=terms*fit(:,2); slope=terms*(fit(:,3)-fit(:,1))/12;
assert(abs(slope)<p.kHi);s.s3=nominal+slope*trueChange;
at=start(:)+N+lag+1;
u=run83_case(s,p,'matlab');p.commonBound=.05;b=run83_case(s,p,'matlab');
assert(isequal(u.code(at),[0;0;0]) && isequal(b.code(at),[1;-1;1]));
if withNative
    v=run83_case(s,p,'native');assert(isequal(v.code,b.code) && isequal(v.edge,double(b.edge)));
    assert(max(abs(v.evidence-b.evidence))<1e-7);
end
result=table(["真实频差";"参考相位";"参考相位与共模同变"],at-1,b.deltaRef(at),b.evidence(at),u.code(at),b.code(at),...
    'VariableNames',{'scenario','tick','jump_mHz','evidence_mHz','unknown','assume005'});
disp(result);
end
