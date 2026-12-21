function fit=fit85b(cache,dest,ids,n)
% 仅用于单轨消融。最终系数由 select85b 选择。每条轨迹分别消去常数，避免把起振角差写入增益。
if nargin<3,ids=[1:3 22:30];end
if nargin<4,n=12;end
assert(all(ismember(ids,[1:3 22:30])));
for m=1:3
    X=[];z=[];
    for id=ids
        a=load(fullfile(cache,sprintf('m%d_%02d.mat',m,id)));r=a.r;assert(a.p.omega==0);
        [ang,~,F]=bias85b(r.az,r.s3,r.phi2,r.gain);F=F(:,1:n);A=cumsum(F,1)/1700;
        ok=r.t>=.5;A=A(ok,:);ang=ang(ok);
        X=[X;A-mean(A,1)];z=[z;ang-mean(ang)]; %#ok<AGROW>
    end
    k=X\z;
    fit(m)=struct('mode',m,'training',ids,'coeff',k,'condition',cond(X),'rms_urad',1e6*sqrt(mean((X*k-z).^2))); %#ok<AGROW>
    fprintf('mode%d fit residual %.4g condition %.4g\n',m,fit(m).rms_urad,cond(X));
end
if nargin>1 && ~isempty(dest)
    f=fopen(dest,'w','n','UTF-8');assert(f>=0);fprintf(f,'%s\n',jsonencode(fit,'PrettyPrint',true));fclose(f);
end
end
