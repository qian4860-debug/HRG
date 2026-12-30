function R=verify95_aaf(dest)
% 分别扫共漂、反漂及单轴漂移，用标称预扣测相位和时延告警。
% Frozen #94 standalone phantom. Sweep corner drift and mismatch, never refit.
if nargin<1,dest=fileparts(mfilename('fullpath'));end
archive=fileparts(which('verify94_mainpilot.m'));
prev=readtable(fullfile(archive,'pilot94_standalone.csv'));
p=case92(200,50,50); m='WA95_AAF_Pilot';
assert(~bdIsLoaded(m)); load_system(which([m '.slx']));
cl=onCleanup(@()close_system(m,0));
% tolerance in percent. Additional points expose the early alarm boundary.
d=[.005 .01 .02 .04 .05 .1 .15 .2 .25 .3 .4 .5 .75 1:5]';
d=[-flipud(d); d]; z=zeros(size(d));
D=[0 0;d d;d -d;d z;z d]; L=size(D,1); F=400; N=(F+1)*L;
labels=["nominal";repelem(["common";"opposite";"Aonly";"Bonly"],numel(d))];
t=(0:N-1)'/1700; tl=t; tl(2:end)=tl(2:end)-.1/1700;
cols={'nominal_kHz','pattern','tolA_pct','tolB_pct','arch94_nominal_mrad',...
    'trueCV_mrad','nativeCV_mrad','diffErrEnd_mrad','rawAAFdiff6800_mrad',...
    'uncompensatedTotalErr_mrad','tauA_ns','tauB_ns','validFrames','alarmFrames',...
    'phasePass','cleanPass','nativeDiscDiff','nativeMaxContErr'};
rows=cell(3*L,numel(cols)); ir=0;
for cut=[120 200 300]
    base=prev.diffErrEnd_mrad(prev.aaf_kHz==cut); assert(isscalar(base));
    actualHz=cut*1e3*(1+D/100);
    cv=[p.fcA0 p.fcB0]; fp=cv.*[1.0006 .9994];
    pole=@(fc,h)atan2(-exp(-2*pi*fc/p.fs)*sin(2*pi*h*p.f0/p.fs),...
                       1-exp(-2*pi*fc/p.fs)*cos(2*pi*h*p.f0/p.fs));
    truth=-1e3*diff(pole(fp,1)-pole(cv,1));
    % Generate the forward phase from an analog complex transfer function,
    % holding pilot amplitudes at 0.12 as in the archived #94 IQ fixture.
    aaf=@(h)angle(1./(1+sqrt(2)*1i*h*p.f0./actualHz-(h*p.f0./actualHz).^2));
    extra=-1e3*diff(aaf(1),1,2);
    input=cell(1,10);
    for ax=1:2
        for k=1:2
            h=1+4*k; theta=aaf(h); theta=theta(:,ax)+pole(fp(ax),h);
            v=repelem(theta,F+1); j=4*(ax-1)+2*k;
            input{j-1}=.12*cos(v); input{j}=.12*sin(v);
        end
    end
    input{9}=25*ones(N,1); input{10}=repmat([0;ones(F,1)],L,1);
    ref=cell(1,8); [ref{:}]=track95_aaf(p,cut*1e3,input{:});
    ds=Simulink.SimulationData.Dataset;
    for k=1:10
        x=input{k}; ds=ds.addElement(timeseries([x;x(end)],[tl;t(end)+1/1700]));
    end
    si=Simulink.SimulationInput(m);
    si=si.setVariable('aafFc_Hz',cut*1e3,'Workspace',m);
    si=si.setExternalInput(ds); si=si.setModelParameter('StopTime',num2str(t(end),17));
    o=sim(si); y=o.yout; assert(y.numElements==8);
    nat=zeros(N,8);
    for k=1:8, nat(:,k)=double(y.getElement(k).Values.Data(:)); end
    assert(all(isfinite(nat),'all')&&all(isfinite([ref{:}]),'all'));
    delta=abs(nat-[ref{:}]);
    assert(nnz(delta(:,6:8))==0 && max(delta(:,1:5),[],'all')<1e-9);
    for i=1:L
        idx=(i-1)*(F+1)+(1:F+1); b=idx(end);
        v=sum(nat(idx,6)); a=sum(nat(idx,7)); err=abs(nat(b,3)-truth);
        pass=(err<.05 && v==F); ir=ir+1;
        rows(ir,:)={cut,labels(i),D(i,1),D(i,2),base,truth,nat(b,3),err,...
            extra(i),abs(nat(b,3)-truth-extra(i)),nat(b,4),nat(b,5),v,a,...
            pass,pass && a==0,nnz(delta(idx,6:8)),max(delta(idx,1:5),[],'all')};
    end
end
R=cell2table(rows,'VariableNames',cols);
writetable(R,fullfile(dest,'aaf95_sweep.csv'));
disp(R(R.pattern=="nominal",{'nominal_kHz','arch94_nominal_mrad','diffErrEnd_mrad','validFrames','alarmFrames'}));
% Grid brackets, not interpolated part tolerances. First failure in either sign.
cols2={'nominal_kHz','pattern','phasePassThrough_pct','phaseFirstFail_pct',...
    'cleanPassThrough_pct','cleanFirstFail_pct','worst2pct_mrad','maxTau2pct_ns'};
rows2=cell(12,numel(cols2)); i=0;
for cut=[120 200 300]
    for kind=["common","opposite","Aonly","Bonly"]
        sub=R(R.nominal_kHz==cut&R.pattern==kind,:);
        level=max(abs(sub.tolA_pct),abs(sub.tolB_pct));
        assert(nnz(level==2)==2);
        [pa,pb]=bracket(level,sub.phasePass);
        [ca,cb]=bracket(level,sub.cleanPass);
        i=i+1; rows2(i,:)={cut,kind,pa,pb,ca,cb,max(sub.diffErrEnd_mrad(level==2)),...
            max(abs([sub.tauA_ns(level==2);sub.tauB_ns(level==2)]))};
    end
end
writetable(cell2table(rows2,'VariableNames',cols2),fullfile(dest,'aaf95_limits.csv'));
end

function [a,b]=bracket(level,pass)
fails=level(~pass);
if isempty(fails),a=max(level); b=NaN; return; end
b=min(fails); a=max([0;level(level<b)]);
end
