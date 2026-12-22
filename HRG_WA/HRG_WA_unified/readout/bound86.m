function q=bound86(cm,witness,valid,accepted,t1,budget)
% 仅在接收时刻输出相邻窗口共模误差差分的条件上界，mHz。负值为无界。
% valid 必须包含两源独立性、端点一致、质量检查和失效标志。budget 为旁证差分预算。
cm=cm(:);witness=witness(:);valid=valid(:);accepted=accepted(:);t1=t1(:);budget=budget(:);
n=numel(cm);if isscalar(budget),budget=repmat(budget,n,1);end
assert(isequal([numel(witness) numel(valid) numel(accepted) numel(t1) numel(budget)],n*ones(1,5)));
q.U=-ones(n,1);q.usable=false(n,1);q.residual=zeros(n,1);q.reason=zeros(n,1);
ok=false;last=-1;r=0;
for k=find(accepted==1)'
    good=valid(k)==1 && abs(cm(k))<=900 && abs(witness(k))<=900 && t1(k)>=0 && t1(k)<=2^52 && ...
        budget(k)>=0 && budget(k)<=1800;
    if ~good
        q.reason(k)=1;
    elseif ~ok || t1(k)-last~=425
        q.reason(k)=2;
    else
        q.residual(k)=abs((cm(k)-witness(k))-r);
        q.U(k)=q.residual(k)+budget(k);q.usable(k)=true;q.reason(k)=3;
    end
    last=t1(k);ok=good;r=cm(k)-witness(k);
end
end
