function result=select85b(cache,dest)
% 仅按18条零转速标定轨逐轨留出，按末秒残差均方根选择特征和正则权重。
ids=[1:3 22:30 35:40];choices={1:3,[1:4 6],[1:4 6:8],[1:4 6:10],[1:4 6:11],1:12};
for m=1:3
    for i=1:numel(ids)
        a=load(fullfile(cache,sprintf('m%d_%02d.mat',m,ids(i))));assert(a.p.omega==0);r=a.r;
        [z,~,F]=bias85b(r.az,r.s3,r.phi2,r.gain);
        D=[cumsum(F,1)/1700 z]*1e6;t=r.t;idx=t>=.5;
        H=D(idx,:)-mean(D(idx,:),1);G(:,:,i)=(H'*H)/size(H,1); %#ok<AGROW>
        I=t>1;v=t(I)-mean(t(I));S(i,:)=v'*D(I,:)/(v'*v); %#ok<AGROW>
    end
    all=sum(G,3);best=inf;trace=[];
    for j=1:numel(choices)
        u=choices{j};
        for l=[0 .00001 .0001 .001 .01]
            err=zeros(numel(ids),1);
            for i=1:numel(ids)
                M=all-G(:,:,i);k=(M(u,u)+l*eye(numel(u)))\M(u,end);
                err(i)=S(i,end)-S(i,u)*k;
            end
            metric=sqrt(mean(err.^2));trace(end+1,:)=[j l metric max(abs(err))]; %#ok<AGROW>
            if metric<best
                best=metric;bc=zeros(12,1);bc(u)=(all(u,u)+l*eye(numel(u)))\all(u,end);
                chosen=j;ridge=l;keep=err;
            end
        end
    end
    result(m)=struct('mode',m,'training',ids,'coeff',bc,'choice',chosen,'ridge',ridge,...
        'cv_rms_urad_s',best,'validation',keep,'candidates',trace); %#ok<AGROW>
    disp([m chosen ridge best]);disp(bc');
end
if nargin>1
    f=fopen(dest,'w','n','UTF-8');assert(f>=0);fprintf(f,'%s\n',jsonencode(result,'PrettyPrint',true));fclose(f);
end
end
