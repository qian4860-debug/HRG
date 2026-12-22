function q=bound86b(cm,witness,valid,accepted,t1,budget,w3,w3Valid,w3T1,w3Budget,triMargin,cmLimit)
% 第86B号双源+正交第三物理域旁证三源动态可信上界。
% 原因码：0 无包，1 质量失败，2 等待相邻对，3 有效有界，5 三源检出C+W共同污染(Layer-2隔离)。
% 当 w3Valid=0 时优雅退化为标准双源上界(与bound86完全一致)，由Layer-1抵消守卫兜底。
if nargin<11 || isempty(triMargin),triMargin=0.05;end
if nargin<12 || isempty(cmLimit),cmLimit=900;end
cm=cm(:);witness=witness(:);valid=valid(:);accepted=accepted(:);t1=t1(:);budget=budget(:);
n=numel(cm);
if isscalar(budget),budget=repmat(budget,n,1);end
if nargin<7 || isempty(w3),w3=zeros(n,1);end
if nargin<8 || isempty(w3Valid),w3Valid=zeros(n,1);end
if nargin<9 || isempty(w3T1),w3T1=t1;end
if nargin<10 || isempty(w3Budget),w3Budget=0.30*ones(n,1);end
w3=w3(:);w3Valid=w3Valid(:);w3T1=w3T1(:);w3Budget=w3Budget(:);
if isscalar(w3Budget),w3Budget=repmat(w3Budget,n,1);end

q.U=-ones(n,1);q.usable=false(n,1);q.residual=zeros(n,1);q.reason=zeros(n,1);
q.jointTri=false(n,1);q.w3Confirmed=false(n,1);
ok=false;okW3=false;last=-1;r12=0;r13=0;r23=0;
for k=find(accepted==1)'
    good=valid(k)==1 && abs(cm(k))<=cmLimit && abs(witness(k))<=cmLimit && t1(k)>=0 && t1(k)<=2^52 && ...
        budget(k)>=0 && budget(k)<=1800;
    w3good=good && w3Valid(k)==1 && w3T1(k)==t1(k) && abs(w3(k))<=cmLimit && ...
        w3Budget(k)>=0 && w3Budget(k)<=1800;
    adj=ok && (t1(k)-last==425);
    if ~good
        q.reason(k)=1;
    elseif ~adj
        q.reason(k)=2;
    else
        res12=abs((cm(k)-witness(k))-r12);
        triAdj=w3good && okW3;
        jTri=false;
        if triAdj
            res13=abs((cm(k)-w3(k))-r13);
            res23=abs((witness(k)-w3(k))-r23);
            D13=budget(k)+w3Budget(k)+triMargin;
            jTri=(res13>D13) && (res23>D13);
        end
        if jTri
            q.jointTri(k)=true;
            q.residual(k)=res12;
            q.U(k)=-1;q.usable(k)=false;q.reason(k)=5;
        else
            q.residual(k)=res12;
            q.U(k)=res12+budget(k);q.usable(k)=true;q.reason(k)=3;
            q.w3Confirmed(k)=triAdj;
        end
    end
    last=t1(k);ok=good;okW3=w3good;
    r12=cm(k)-witness(k);r13=cm(k)-w3(k);r23=witness(k)-w3(k);
end
end
