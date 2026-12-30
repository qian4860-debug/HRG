function T=fixed95_verify_readout(dest)
% 用 MATLAB 整数递推核验滤波、相位补偿及导频积分。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
p=case93(200,50,1,0);[coef,t]=fixed95_rom(p);
m='WA95_Fixed_Readout';load_system(m);guard=onCleanup(@()close_system(m,0));
n=800*36+1; tick=mod((0:n-1)',800); reset=double(tick==0);
ph=2*pi*(0:n-1)'/200;
v1=.08*sin(ph)+.12*cos(5*ph-.8)+.12*cos(9*ph-1.1);
v2=.13*cos(ph)+.12*cos(5*ph-.9)+.12*cos(9*ph-1.2);
a=1.05+.03*cos(ph/300);b=-.98-.02*cos(ph/300);
r=.909+.01*sin(ph/300); k=-.92+.04*sin(ph/200);
F=[19 19 22 22 23 23 0 0];
iv=round([v1 v2 a b r k tick reset].*(2.^F)); x=iv./(2.^F);
eq=0;ap=0;u0=0;mac=zeros(1,8);pilot=mac;peak=0;
ref=zeros(n,10);clip=0;
for i=1:n
    u=iv(i,1);
    v=2*(iv(i,3)*u+iv(i,4)*u0)*8+iv(i,5)*eq;
    newEq=round(v/2^23);
    z=eq*2^23+(newEq-ap)*iv(i,6);newAp=round(z/2^23);
    clip=clip+nnz(abs([newEq newAp])>=2^23);
    eq=newEq; ap=newAp;u0=u;
    if reset(i),pilot=round(mac/(150*2^16));mac=zeros(1,8);end
    h=coef(min(numel(t),max(1,1+tick(i)-t(1))),:);
    mac=mac+[u*h iv(i,2)*h];
    peak=max([peak abs(mac) abs(v) abs(z)]);assert(peak<2^47);
    ref(i,:)=[eq/2^22 ap/2^22 pilot/2^23];
end
y=fixed95_sim(m,p.fs,x);dv=nnz(y~=ref);
T=table(n,dv,peak,clip,'VariableNames',{'ticks','codeDifferences','peakInt48','saturation24'});
writetable(T,fullfile(dest,'fixed95_readout_cases.csv'));disp(T);
writetable(array2table([t coef],'VariableNames',{'tick','cos5Q20','negSin5Q20','cos9Q20','negSin9Q20'}),fullfile(dest,'fixed95_hann_rom.csv'));
ix=1:2401;
fixed95_vectors(dest,'readout',[x(ix,:) ref(ix,:)],[F 22 22 repmat(23,1,8)],...
    {'uAQ19','uBQ19','alphaQ22','betaQ22','repoleQ23','apCoeffQ23','tick','reset','eqQ22','apQ22',...
    'IA1Q23','QA1Q23','IA2Q23','QA2Q23','IB1Q23','QB1Q23','IB2Q23','QB2Q23'});
assert(dv==0);
end
