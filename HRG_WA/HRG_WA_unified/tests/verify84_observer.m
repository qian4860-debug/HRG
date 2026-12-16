function report=verify84_observer(project,cache84,dest)
% 直接从折返相位驱动独立鉴频器，再按标量时序回放到导航图。端点丢失和失锁各测一次。
here=fileparts(mfilename('fullpath'));root=fileparts(here);
if nargin<1,project=fileparts(root);end
if nargin<2,cache84=fullfile(tempdir,'WA84_blind');end
if nargin<3,dest=here;end
old=path;reset=onCleanup(@()path(old)); %#ok<NASGU>
for dir={'Parameter','readout','fixtures','tests'},addpath(fullfile(root,dir{1}));end
m='WA_Common_Observer84';assert(~bdIsLoaded(m),'请先关闭同名模型');
load_system(fullfile(root,'readout',[m '.slx']));endModel=onCleanup(@()close_system(m,0)); %#ok<NASGU>
p=wa84_params();tags={'common','pulse','common','common'};
for j=1:4
    lag=20*mod(j,2);s=case84_blind(project,cache84,2,tags{j},lag);
    n=numel(s.az);t=(0:n-1)';u=zeros(n,1);st=u;locked=u;stamp=u;
    % 只在模拟传感器中积分物理共模量，导航图不能访问真值或标签。
    phase=[0;cumsum(s.df0True_mHz(:))]*(2*pi/(p.fs*1000));
    e=(p.origin:p.N:n-1-lag)';k=e+lag+1;
    r=RandStream('mt19937ar','Seed',840731);
    v=phase(e+1)+11e-6*randn(r,numel(e),1);
    u(k)=atan2(sin(v),cos(v));stamp(k)=e;st(k)=1;locked(k)=1;
    assert(any(abs(diff(u(k)))>pi));
    ref=add84_common(s);
    if j>=3
        % 缺少端点时保留上次输出和旧时标。下一拍无法形成相邻区间。
        a=11;
        if j==3
            locked(k(a))=0;bad=k(a):k(a+2)-1;
        else
            st(k(a))=0;bad=k(a+1):k(a+2)-1;
            ii=k(a):k(a+1)-1;
            ref.common_mHz(ii)=ref.common_mHz(k(a)-1);
            ref.commonT1(ii)=ref.commonT1(k(a)-1);
        end
        ref.commonValid(bad)=0;ref.commonT1(bad)=-1;ref.common_mHz(bad)=0;
    end
    ds=Simulink.SimulationData.Dataset;
    ds=ds.addElement(timeseries(u,t),'phase_rad');
    ds=ds.addElement(timeseries(stamp,t),'endpoint');
    ds=ds.addElement(timeseries(st,t),'strobe');
    ds=ds.addElement(timeseries(locked,t),'valid');
    in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(n-1));
    out=sim(in.setExternalInput(ds));assert(out.yout.numElements==3);
    cols={'common_mHz','commonValid','commonT1'};
    for i=1:3
        y=out.yout.getElement(i).Values;assert(isequal(y.Time,t));
        s.(cols{i})=double(y.Data(:));err(i)=max(abs(s.(cols{i})-ref.(cols{i}))); %#ok<AGROW>
    end
    assert(all(err<=[1e-9 0 0]));
    x=run84_case(ref,p);y=run84_case(s,p,'native');
    for f={'independent','allowed','edge','code','refUse','angleValid','epoch','dirValid','directionPublished'}
        assert(all(x.(f{1})==y.(f{1})),f{1});
    end
    navErr=max(abs(x.anglePublished-y.anglePublished));assert(navErr<1e-9);
    if j<=2,assert(any(y.edge) && all(y.code(y.edge==1)==2*(j==2)-1));end
    cases(j)=struct('kind',tags{j},'delay',lag,'unlock',j==3,'lostEndpoint',j==4,...
        'phaseWraps',nnz(abs(diff(u(k)))>pi),'error',err,'angleError_rad',navErr,...
        'decisions',y.code(y.edge==1),'pairs',nnz(y.independent)); %#ok<AGROW>
end
report=struct('release',version('-release'),'frames',n*4,'cases',cases);
if ~isempty(dest)
    f=fopen(fullfile(dest,'observer84.json'),'w');assert(f>=0);
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
end
end
