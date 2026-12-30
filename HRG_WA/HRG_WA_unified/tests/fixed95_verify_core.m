function result=fixed95_verify_core(dest)
% 逐拍核对方向与 DAC 模块，输出差异计数和代表向量。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
orig=rng; keep=onCleanup(@()rng(orig));
m='WA95_Fixed_Direction';load_system(m); guard=onCleanup(@()close_system(m,0));
M=3400; rates=repelem([0;10;-10;0;-10;10;10;10;10],M); N=numel(rates);
ready=double((1:N)'>=816); valid=ready; blank=zeros(N,1);
valid(6*M+(1:17))=0; blank(7*M+(1:425))=1;ready(8*M+1)=0;
seeds=[92017 92017 93001:93024];
rows=[];
for k=1:numel(seeds)
    rng(seeds(k),'twister'); amp=5*double(k>1);
    a=1e-6*(cumsum(rates)/1700+amp*randn(N,1));
    f=slope(a,136);s=slope(a,816); fr=round(f*2^22)/2^22;sr=round(s*2^22)/2^22;
    assert(all(abs([fr;sr])<2));
    x=[fr sr ready valid blank];[d,v,z]=fixed95_direction(fr,sr,ready,valid,blank);
    y=fixed95_sim(m,1700,x); old=direction94(f,s,ready,valid,blank);
    rows(end+1,:)=[seeds(k) amp N nnz(y~=[d v z]) nnz(old~=d) nnz(d(~valid|blank|~ready))];
    if k==2
        ix=1:12000;
        fixed95_vectors(dest,'direction',[x(ix,:) d(ix) v(ix) z(ix)],[22 22 0 0 0 0 0 22],...
            {'r80Q22','r480Q22','ready','angleValid','blank','direction','valid','slowQ22'});
    end
end
result.direction=rows;
writetable(array2table(rows,'VariableNames',{'seed','noise','ticks','codeDifferences','vsFloatDecisions','invalidReleases'}),fullfile(dest,'fixed95_direction_cases.csv'));
clear guard
m='WA95_Fixed_DAC';load_system(m); guard=onCleanup(@()close_system(m,0));
p=case93(200,50,1,0);
t=(0:7999)';gate=double(mod(t,800)<200); u=.31*sin(2*pi*t/200)+.0021*cos(2*pi*t/97);
u(815:895)=.65;u(1640:1760)=-.7;
u=min(2^23-1,max(-2^23,round(u*2^24)))/2^24;
rows=[];
for b=[14 16 20]
    for dm=0:2
        opts=struct('v94_dacMode',dm,'v94_dacFS',2^b,'v94_dacNeg',-2^(b-1),'v94_dacPos',2^(b-1)-1);
        [code,carry,peak]=fixed95_dac(u,gate,b,dm,200);
        y=fixed95_sim(m,p.fs,[u gate],opts);
        rows(end+1,:)=[b dm numel(t) nnz(y(:,2:3)~=[code carry]) peak max(abs(carry)) nnz(code(gate==0))];
        if b==16&&dm==2
            fixed95_vectors(dest,'dac',[u gate code carry],[24 0 0 22],{'commandQ24','gate','code','carryQ22'});
        end
    end
end
result.dac=rows;
writetable(array2table(rows,'VariableNames',{'bits','mode','ticks','codeDifferences','peakInt48','maxCarry','offGate'}),fullfile(dest,'fixed95_dac_cases.csv'));
fprintf('Direction differences %d, DAC differences %d\n',sum(result.direction(:,4)),sum(result.dac(:,4)));
assert(~any(result.direction(:,4))&&~any(result.dac(:,4)));
end
function r=slope(a,w)
x=(0:w-1)'-(w-1)/2;r=filter(flipud(x)*1700e3/(x'*x),1,a);
end
