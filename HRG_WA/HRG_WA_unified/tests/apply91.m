function F=apply91(F,n)
% 只允许改变零偏模型的三个常温项，标度、热参数与方向门均冻结。
D=readtable(fullfile(fileparts(mfilename('fullpath')),sprintf('trim91_%d.csv',n)));
assert(isequal(D.term,[14;18;19]) && all(isfinite(D.delta)));
k=F(2).coeff(:);k(D.term)=k(D.term)+D.delta;F(2).coeff=k;
end
