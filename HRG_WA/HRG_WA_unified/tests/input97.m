function in=input97(m,p,b,arm,cal,unseen,eqStepQ16)
% 配置 WA97_Nav_N200 物理表头、mypipe2217 转换器预算、第 92 号独立资格与 #97 参数。
if nargin<4,arm=3;end
if nargin<5,cal=3;end
if nargin<6,unseen=0;end
if nargin<7,eqStepQ16=32768;end
in=input96(m,p,b);
c=coeff97(arm,cal,unseen,eqStepQ16);
for nm=fieldnames(c)'
    in=in.setVariable(nm{1},c.(nm{1}),'Workspace',m);
end
end
