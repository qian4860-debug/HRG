function fits=fit85c(cache,dest)
% 三模式独立联合标定。角度积分为微弧度，外部正反转速率仅用于离线拟合。
% 以每条曲线去均值去除起振截距。正负对的偶项刻画偏移，奇项含标度和偏置特征泄漏。
prior=jsondecode(fileread(fullfile(fileparts(which('case85b')),'fit85b.json')));
zero=[1:3 22:30 35:40];pairs=reshape(41:56,2,[]);
for m=1:3
    u=find(prior(m).coeff~=0);k=numel(u);N=k+2;
    A=zeros(N,N);G=zeros(N,N,8);S=zeros(2,N,8);
    for id=zero
        [H,~,speed]=obs(cache,m,id,u);assert(speed==0);A=A+H'*H;
    end
    for j=1:8
        [L,l,neg]=obs(cache,m,pairs(1,j),u);[R,r,pos]=obs(cache,m,pairs(2,j),u);
        assert(pos>0 && pos==-neg);
        even=(R+L)/2;odd=(R-L)/2;
        G(:,:,j)=2*(even'*even+odd'*odd);
        S(:,:,j)=[(r+l)/2;(r-l)/2];
    end
    % 每个速度对整组留出。每折用其余七组拟合，用八折汇总损失选择静态权重与标度收缩。
    trace=[];best=inf;M=sum(G,3);
    for w=[1 4 16 64]
        for shrink=[0 .5 2 8]
            e=zeros(8,2);
            for j=1:8
                a=solve(w*A+M-G(:,:,j),shrink);
                e(j,:)=(S(:,:,j)*[-a;1]/(1+a(end)))';
            end
            loss=sqrt(mean(sum(e.^2,2)));
            trace(end+1,:)=[w shrink loss sqrt(mean(e.^2))]; %#ok<AGROW>
            if loss<best
                best=loss;weight=w;penalty=shrink;err=e;
            end
        end
    end
    D=weight*A+M;
    [v,corrMax,condition,rnk]=solve(D,penalty);
    coeff=zeros(12,1);coeff(u)=v(1:k);gain=1+v(end);
    assert(gain>.9 && gain<1.1 && rnk==k+1);
    fits(m)=struct('mode',m,'zero',zero,'pairs',pairs,'coeff',coeff,'gain',gain,...
        'weight',weight,'shrinkage',penalty,'pairCV',err,'rms',best,'grid',trace,...
        'maxCoupling',corrMax,'designCondition',condition,'designRank',rnk); %#ok<AGROW>
    fprintf('m%d gain %.8f weight %d penalty %g CV %.5f corr %.5g cond %.4g\n',m,gain,weight,penalty,best,corrMax,condition);
end
if nargin>1 && ~isempty(dest)
    f=fopen(dest,'w','n','UTF-8');assert(f>=0);fprintf(f,'%s\n',jsonencode(fits,'PrettyPrint',true));fclose(f);
end
end

function [H,S,speed]=obs(cache,m,id,u)
a=load(fullfile(cache,sprintf('m%d_%02d.mat',m,id)));r=a.r;speed=a.p.omega*1e6;
[z,~,F]=bias85b(r.az,r.s3,r.phi2,r.gain);t=r.t;
D=[cumsum(F(:,u),1)*1e6/1700 speed*t z*1e6-speed*t];
I=t>=.5;H=(D(I,:)-mean(D(I,:),1))/sqrt(nnz(I));
I=t>1;v=t(I)-mean(t(I));S=v'*D(I,:)/(v'*v);
end

function [a,c,condition,rnk]=solve(H,s)
% 按列尺度归一；秩和条件数均取加惩罚之前的设计矩阵。
X=H(1:end-1,1:end-1);d=sqrt(diag(X));R=X./(d*d');
c=max(abs(R(1:end-1,end)));condition=sqrt(cond(R));rnk=rank(R);
R(end,end)=R(end,end)+s;
a=(R\(H(1:end-1,end)./d))./d;
end
