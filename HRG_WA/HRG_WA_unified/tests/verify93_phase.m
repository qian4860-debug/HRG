function results=verify93_phase(dest)
% 见证台架的输入、真值评分和原生逐拍对照。温度估计噪声与两条激励相互独立。
% N200 对已保存的原生图。N256 临时同源建图，避免把不同采样率混入一套常量。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
rates=[200 256];fs=1700;rows={};time=(0:4*fs)'/fs;
keys=["common","differential","up","down","step","drop","pathDelay","gain","clip","tempEdge"];
for n=rates
    p=case92(n,50,50);p.frames=numel(time)-1;
    m='WA93_Phase';if n~=200,m='WA93_Phase256_Test';end
    assert(~bdIsLoaded(m));
    if n==200
        load_system(m);
    else
        new_system(m);
    end
    close=onCleanup(@()close_system(m,0));
    if n~=200
        set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/fs,17),...
            'EnableMultiTasking','off','ReturnWorkspaceOutputs','on','SaveTime','off',...
            'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
        g=plant83Graph(m);track93_phase_graph(g,p);
        names={'iA','qA','iB','qB','T_hat','enabled'};
        for b=1:numel(names)
            set_param([m '/' names{b}],'SampleTime',num2str(1/fs,17),'Interpolate','off');
        end
        g.finish();
    end
    for j=1:numel(keys)
        kind=keys(j);seed=93100+j+n;extra=struct;p.tempRate=0;
        d=.0006*ones(size(time));e=-d;gap=(time>=2 & time<2.1);
        switch kind
            case "common"
                e=d;
            case {"up","down"}
                p.tempRate=20*(2*(kind=="up")-1);
                d=.0006*sin(2*pi*.35*time);e=-d;
            case "step"
                d(time>=2)=-.0006;e=-d;
            case "pathDelay"
                d(:)=0;e(:)=0;extra.lagA=-.0002;
            case "gain"
                d(:)=0;e(:)=0;extra.level=.60;
            case "clip"
                extra.level=1.3;
        end
        p.tempC=25-2*p.tempRate;
        [iA,qA,iB,qB]=witness93_phase(p,d,e,seed,extra);
        stream=RandStream('mt19937ar','Seed',seed+10000);
        est=p.tempC+time*p.tempRate+.002*randn(stream,numel(time),1);
        enable=ones(size(time));
        if kind=="drop",iB(gap)=0;qB(gap)=0;end
        if kind=="tempEdge",enable(gap)=0;end
        [a,b,dphi,valid]=track93_phase(p,iA,qA,iB,qB,est,enable);
        [disc,err]=native(m,time,{iA,qA,iB,qB,est,enable},a,b,dphi,valid);
        % 同时刻真值与一帧延时观察比较，误差包括相位跟踪的因果延迟。
        fA=p.pa*(1+d);fB=p.pb*(1+e);
        exact=(phase(fA,p)-phase(p.fcA0,p)-phase(fB,p)+phase(p.fcB0,p))*1e3;
        use=time>.3 & valid==1;
        t90=NaN;
        if kind=="step"
            hit=find(time>=2 & abs(dphi-exact)<=.1*abs(exact(end)-exact(1)),1);
            t90=(time(hit)-2)*1e3;
        end
        if kind=="drop" || kind=="tempEdge"
            assert(~any(valid(gap)) && nnz(~valid)==171);
        elseif kind=="clip"
            assert(~any(valid));
        else
            assert(nnz(~valid)==1);
        end
        if kind=="pathDelay",assert(mean(abs(dphi(use)))>.18);end
        rows{end+1}=struct('N',n,'test',kind,'seed',seed,'ramp_Cps',p.tempRate,...
            'samples',numel(valid),'accepted',nnz(valid),'rmseHzA',rmsval(a(use)-fA(use)),...
            'rmseHzB',rmsval(b(use)-fB(use)),'before_mrad',rmsval(exact(use)),...
            'after_mrad',rmsval(dphi(use)-exact(use)),'estimate_mrad',mean(dphi(use)),...
            't90_ms',t90,'discDiff',disc,'maxCont',err); %#ok<AGROW>
    end
    clear close
end
results=struct2table([rows{:}]);writetable(results,fullfile(dest,'phase93_witness.csv'));
end
function r=rmsval(x)
r=sqrt(mean(x.^2));
end
function y=phase(f,p)
z=exp(-2*pi*f/p.fs);w=2*pi*p.f0/p.fs;
y=atan2(-z*sin(w),1-z*cos(w));
end
function [disc,err]=native(m,t,x,a,b,dphi,v)
ts=t(2);loadAt=t;loadAt(2:end)=loadAt(2:end)-.1*ts;
ds=Simulink.SimulationData.Dataset;
for k=1:numel(x)
    z=x{k};ds=ds.addElement(timeseries([z;z(end)],[loadAt;t(end)+ts]));
end
in=Simulink.SimulationInput(m);in=in.setExternalInput(ds);
in=in.setModelParameter('StopTime',num2str(t(end),17));
out=sim(in);y=out.yout;assert(y.numElements==4);
data=@(k)double(y.getElement(k).Values.Data(:));
disc=nnz(data(4)~=v);
err=max(abs([data(1)-a;data(2)-b;data(3)-dphi]));
assert(disc==0 && err<1e-7,'Phase witnesses inconsistent: discrete = %d, max abs = %.9g',disc,err);
end
