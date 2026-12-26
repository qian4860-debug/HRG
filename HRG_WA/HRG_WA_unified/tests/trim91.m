function C=trim91(cache,n,project,dest)
% 探索性补试。八个独立零速姿态，只拟合常数及一阶驻波谐波，禁止真角和运动样本。
if nargin<3,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<4,dest=fileparts(mfilename('fullpath'));end
F=jsondecode(fileread(fullfile(project,'HRG_WA_unified','tests','fit90.json')));f=F(2);
[p,m]=case91(n,2,0);assert(~bdIsLoaded(m));load_system(m);done=onCleanup(@()close_system(m,0));
D=carrier85_params();D.splitHz=p.splitCal;B=zeros(8,3);s=zeros(8,1);
for k=1:8
    p.betaDeg=(k-1)*11.25;p.seedOffset=31000+k;
    r=capture91(sim(input91(m,p,2)),p.frames);
    save(fullfile(cache,sprintf('trim%d_%d.mat',n,k)),'p','r');
    y=bias90(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK,f.coeff,f.gain,f.r2phi,D);
    a=r.az-2*D.modalAxis;
    H=cumsum([ones(size(a)) cos(a) sin(a)])/(1700*f.gain);
    I=r.t>1.2 & r.t<=2.2;z=r.t(I)-mean(r.t(I));z=z/(z'*z);
    B(k,:)=z'*H(I,:);s(k)=1e6*(z'*y(I));
end
assert(rank(B)==3 && cond(B)<2);delta=B\s;
C=table([14;18;19],delta,'VariableNames',{'term','delta'});
writetable(C,fullfile(dest,sprintf('trim91_%d.csv',n)));
A=array2table([(0:7)'*11.25 (31001:31008)' B s s-B*delta],...
    'VariableNames',{'betaSet','seed','constant','cosMode','sinMode','zero','residual'});
writetable(A,fullfile(dest,sprintf('train91_%d.csv',n)));
disp(C);
end
