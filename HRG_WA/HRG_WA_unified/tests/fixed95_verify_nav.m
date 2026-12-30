function T=fixed95_verify_nav(dest,units,cache)
% 对照第 94 号配对结果，核对整机输出时标和五项控制器遥测。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if nargin<2,units=[50 100];end
if nargin<3,cache=tempname;end
if ~isfolder(cache),mkdir(cache);end
checks={};m='WA95_Fixed_Nav_N200';load_system(m);guard=onCleanup(@()close_system(m,0));
u=fileparts(which('verify94_mainpilot'));
diff=readtable(fullfile(u,'diff94_closedloop.csv'));conv=readtable(fullfile(u,'conv94_closedloop.csv'),'TextType','string');
allrows={}; events={}; static={};
for unit=units
    groups=[7 8 9 11];if unit==50,groups=[1 6 groups];end
    for g=groups
        opts=struct('dacBits',16,'dacMode',2,'pilotAmp',.12,'track',0);
        if g<=6,opts.adcBits=16;opts.adcNoiseV=11e-6;
        elseif g<=9,opts.adcBits=20;opts.adcNoiseV=5.27e-6;opts.track=1;end
        if g==11
            [p,b]=case93(200,unit,g,1);old='WA94_Nav_N200';load_system(which([old '.slx']));
            stop=onCleanup(@()close_system(old,0));
            % Archived #94 events lack the continuous late-segment slopes.
            f=fullfile(cache,sprintf('rate94_u%d.mat',unit));
            if isfile(f),z=load(f,'base');base=z.base;else,base=sim(input94(old,p,b,opts));save(f,'base');end
            clear stop
            [y,checks]=acquire(cache,checks,m,p,b,opts,dest);
            edges=round(1700*[2.2 3.8 5.4 7 8.6]);targets=[-1 0 -1 1];
            for h=1:4
                I=(edges(h)+1):edges(h+1);
                events{end+1}=event95(base,y,unit,I,h,targets(h));
            end
            writetable(struct2table(vertcat(events{:})),fullfile(dest,'fixed95_g11.csv'));
            continue
        end
        rows={};
        for j=-1:1
            [p,b]=case93(200,unit,g,j);
            tic; [y,checks]=acquire(cache,checks,m,p,b,opts,dest);
            s=score(y,p,b,j);rows{end+1}=s;allrows{end+1}=s;
            fprintf('unit=%d g%d j=%d rate=%+.6f valid=%d rev=%d fls=%d (%0.1fs)\n',unit,g,j,s.rate,s.valid,s.rev,s.fls,toc);
            writetable(struct2table(vertcat(allrows{:})),fullfile(dest,'fixed95_runs.csv'));
        end
        if g<=6,z=conv(conv.config=="Ref94_16bSAR_16bDEF2AW" & conv.g==g,:);
        else,z=diff(diff.unit==unit & diff.g==g & diff.track==1,:);end
        assert(height(z)==1);
        A=vertcat(rows{:});zero=A(2).rate;scale=100*((A(3).rate-A(1).rate)/20-1);
        dz=zero-z.zero_urads;ds=scale-z.scalePct;
        valid=sum([A.valid]);epoch=max([A.epoch]);rev=sum([A.rev]);fls=sum([A.fls]);
        static{end+1}=struct('unit',unit,'g',g,'zero94',z.zero_urads,'zero95',zero,'scale94',z.scalePct,'scale95',scale,...
            'deltaZero',dz,'deltaScalePct',ds,'angleValid',valid,'epochMax',epoch,'good',sum([A.good]),'rev',rev,'fls',fls,...
            'clips',sum([A.clips]),'pilotValid',sum([A.pilotValid]),'dirCodeDiff',sum([A.dirCodeDiff]),...
            'passDelta',abs(dz)<=.15 && abs(ds)<=.15,'passValidity',valid==5100&&epoch==1&&rev==0&&fls==0);
        T=struct2table(vertcat(static{:}));writetable(T,fullfile(dest,'fixed95_closedloop.csv'));
    end
end
disp(T);
end
function r=score(y,p,b,j)
t=(0:p.frames)'/1700;I=t>1.2&t<=2.2;d=port(y,65);a=port(y,33);e=port(y,39);val=port(y,37);
w=t(I)-mean(t(I));rate=1e6*(w'*a(I))/(w'*w);
[dr,v,s]=fixed95_direction(port(y,34),port(y,35),port(y,32),val,port(y,45));
r=struct('unit',b.unit,'g',b.id,'j',j,'rate',rate,'valid',nnz(val(I)),'epoch',max(e(I)),...
    'good',nnz(d(I)==j & j~=0),'rev',nnz(d(I)*j<0),'fls',nnz(d(I)~=0 & j==0),...
    'clips',nnz(port(y,14)),'pilotValid',nnz(port(y,74).*I),'dirCodeDiff',nnz([dr v s]~=[d port(y,66) port(y,67)]));
end
function r=event95(base,y,u,I,h,target)
r=struct('unit',u,'g',11,'segment',h,'target',target);
for v=1:2
    a=base;if v==2,a=y;end
    d=port(a,65);dc=d(I); first=find(dc==target,1);if isempty(first),first=NaN;end
    A=port(a,33);k=I(end-1699:end);t=(0:1699)'/1700;t=t-mean(t);
    key=num2str(93+v);r.(['firstMs' key])=(first-1)*1000/1700;
    r.(['good' key])=nnz(dc==target);r.(['rate' key])=1e6*(t'*A(k))/(t'*t);
end
r.deltaRate=r.rate95-r.rate94;
end
function x=port(y,i)
x=double(y.yout.getElement(i).Values.Data(:));assert(all(isfinite(x)));
end

function [y,checks]=acquire(cache,checks,m,p,b,opts,dest)
f=fullfile(cache,sprintf('fixed_u%d_g%d_j%d.mat',b.unit,b.id,round(b.omega/10)));
if isfile(f)
    z=load(f,'y','p','b','opts');assert(isequaln(z.p,p)&&isequaln(z.b,b)&&isequaln(z.opts,opts));y=z.y;
else
    y=sim(fixed95_input(m,p,b,opts));save(f,'y','p','b','opts');
end
assert(y.yout.numElements==76);
tm=(0:p.frames)'/1700;maxt=0;
for k=1:76
    z=y.yout.getElement(k).Values;assert(numel(z.Data)==numel(tm)&&all(isfinite(z.Data(:))),'Port %d shape',k);
    maxt=max(maxt,max(abs(z.Time(:)-tm)));
end
assert(maxt<1e-8);
[q,state]=control95_kernel([],p,[port(y,1),port(y,2),port(y,3),port(y,4)]);
err=q(:,5:9)-[port(y,5),port(y,6),port(y,7),port(y,8),port(y,9)];
checks{end+1}=struct('unit',b.unit,'g',b.id,'omega',b.omega,'frames',numel(tm),'ports',76,...
    'maxTimingError',maxt,'feedbackMismatch',nnz(err),'maxAbs',max(abs(err),[],'all'),...
    'ctrlSat',state.satCount,'peakInt',state.peak);
writetable(struct2table([checks{:}]),fullfile(dest,'fixed95_control_checks.csv'));
end
