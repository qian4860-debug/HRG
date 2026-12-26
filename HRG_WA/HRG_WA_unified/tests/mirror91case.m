function [p,m]=mirror91case(mode,n,id,j)
% 复用 M2 同组电子/机械参数，仅迁移对应模式 PRL 和 #90 初相。
assert(ismember(mode,[1 3]) && ismember(n,[200 256]) && ismember(id,[2 3]));
p=case91(n,id,j);m=sprintf('WA91_M%d_N%d',mode,n);
p.prl=.25+.25*(mode==1);
fits=jsondecode(fileread(fullfile(fileparts(which('calibrate90_two_temp')),'fit90.json')));
p.phiTrim=p.phiTrim+(fits(mode).phiTrim-fits(2).phiTrim);
end
