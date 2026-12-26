function T=verify93_phasepair(dest)
% 双频附加试验。时延为见证链附加量，独立于主机械表头。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
s=1700;t=(0:4*s)'/s;rows={};lag=.0002/(2*pi*6800)*1e9;
tests=["pole","delay","simultaneous","ramp","witnessMismatch","missing"];
for n=[200 256]
    p=case92(n,50,50);p.frames=numel(t)-1;
    m='WA93_PhasePair';if n==256,m='WA93_PhasePair256_Test';end
    assert(~bdIsLoaded(m));
    if n==200
        load_system(m);
    else
        new_system(m);
    end
    closed=onCleanup(@()close_system(m,0));
    if n==256
        set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/1700,17),...
            'EnableMultiTasking','off','ReturnWorkspaceOutputs','on','SaveTime','off',...
            'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
        graph=plant83Graph(m);track93_phasepair_graph(graph,p);
        for key={'IA','QA','IA3','QA3','IB','QB','IB3','QB3','T_hat'}
            set_param([m '/' key{1}],'SampleTime',num2str(1/1700,17),'Interpolate','off');
        end
    end
    for j=1:numel(tests)
        kind=tests(j);seed=93400+n+j;stream=RandStream('mt19937ar','Seed',seed);
        d=.0006*ones(size(t));p.tempRate=0;nsA=0;nsB=0;extra=0;
        switch kind
            case "delay"
                d(:)=0;nsA=lag;
            case "simultaneous"
                nsA=lag;nsB=-3;
            case "ramp"
                p.tempRate=20;nsA=lag;nsB=-3;d=.0006*sin(2*pi*.35*t);
            case "witnessMismatch"
                d(:)=0;extra=-.0006;
        end
        p.tempC=25-2*p.tempRate;temp=p.tempC+t*p.tempRate;
        [a1,a3]=witness(p,temp,p.gA,.002+p.tc,p.pa,d+extra,nsA,stream);
        [b1,b3]=witness(p,temp,p.gB,.002-p.tc,p.pb,-d,nsB,stream);
        if kind=="missing",a3(t>=2 & t<2.1)=0;end
        x={real(a1),imag(a1),real(a3),imag(a3),real(b1),imag(b1),real(b3),imag(b3),...
            temp+.002*randn(stream,numel(t),1)};
        y=cell(1,8);[y{:}]=track93_phasepair(p,x{:});
        [disc,err]=native(m,t,x,y);
        ref=phase(p,p.pa*(1+d),.002+p.tc,temp)-phase(p,p.fcA0,p.tcA,temp)...
            -phase(p,p.pb*(1-d),.002-p.tc,temp)+phase(p,p.fcB0,p.tcB,temp);
        use=t>.3 & y{5}==1;alarm=nnz(y{6}(use));
        det=min([abs(y{7}(use));abs(y{8}(use))]);assert(det>.2);
        if kind=="missing",assert(nnz(~y{5})==171);else,assert(nnz(~y{5})==1);end
        if kind=="delay",assert(alarm==nnz(use));end
        if kind=="witnessMismatch",assert(alarm==0 && mean(abs(y{1}(use)))>.15);end
        rows{end+1}=struct('N',n,'test',kind,'seed',seed,'true_nsA',nsA,'true_nsB',nsB,...
            'samples',numel(t),'eligible',nnz(use),'alarm',alarm,'minAbsDet',det,...
            'single_mrad',rmsval(y{4}(use)-ref(use)),...
            'paired_mrad',rmsval(y{1}(use)-ref(use)),...
            'rmse_nsA',rmsval(y{2}(use)-nsA),'rmse_nsB',rmsval(y{3}(use)-nsB),...
            'discDiff',disc,'maxCont',err); %#ok<AGROW>
    end
    clear closed
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,'phase93_pair.csv'));
end

function [f1,f3]=witness(p,temp,g,tc,fc,d,ns,stream)
% 频率比 1:3 的两个 0.31 V 正弦在同一条见证 C/V 和 ADC 内叠加。
n=p.n91;F=p.frames;r=1+tc*(temp-25);z=exp(-2*pi*fc*(1+d)./(p.fs*r));
w=2*pi/n;ref=exp(1i*w*[1;3]*(n:3*n-1));prev=exp(-1i*w*[1 3]);
lag=exp(-1i*2*pi*p.f0*ns*1e-9*[1 3]);
h=.31*g*r.*(1-z)./(1-z.*prev).*lag;
base=real(h*prev.');delta=zeros(F,1);tail=0;
for j=1:F
    delta(j)=tail-base(j);
    tail=base(j)+delta(j)*z(j)^(4*n);
end
y=zeros(F+1,2);
for j=1:256:F
    ix=j:min(j+255,F);
    v=real(h(ix,:)*ref)+delta(ix).*z(ix).^(n+1:3*n);
    adc=round((v+p.adcRms*randn(stream,numel(ix),2*n))*32768);
    assert(all(abs(adc)<32767,'all'));
    y(ix+1,:)=(adc*ref')/(32768*n);
end
f1=y(:,1);f3=y(:,2);
end

function r=rmsval(x)
r=sqrt(mean(x.^2));
end

function angle=phase(p,f,tc,temp)
z=exp(-2*pi*f./(p.fs*(1+tc*(temp-25))));w=2*pi*p.f0/p.fs;
angle=1e3*atan2(-z*sin(w),1-z*cos(w));
end

function [disc,err]=native(m,t,x,y)
ts=t(2);loadAt=t;loadAt(2:end)=loadAt(2:end)-.1*ts;
ds=Simulink.SimulationData.Dataset;
for k=1:numel(x)
    z=x{k};ds=ds.addElement(timeseries([z;z(end)],[loadAt;t(end)+ts]));
end
in=Simulink.SimulationInput(m);in=in.setExternalInput(ds);
in=in.setModelParameter('StopTime',num2str(t(end),17));
o=sim(in);v=o.yout;assert(v.numElements==8);
disc=0;err=0;
for k=1:8
    z=double(v.getElement(k).Values.Data(:));
    if k==5 || k==6,disc=disc+nnz(z~=y{k});else,err=max(err,max(abs(z-y{k})));end
end
assert(disc==0 && err<1e-7,'Dual-tone imbalance %d %g',disc,err);
end
