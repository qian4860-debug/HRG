function [p,sha]=protocol84c_holdout()
% 独立盲验协议。归一化换行后核验 SHA-256，防止按结果移动脉冲、调整噪声或替换随机流。
root=fileparts(mfilename('fullpath'));
s=strrep(fileread(fullfile(root,'protocol84c_holdout.json')),sprintf('\r\n'),newline);
md=java.security.MessageDigest.getInstance('SHA-256');md.update(unicode2native(s,'UTF-8'));
sha=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
assert(strcmp(sha,'7104da98ffc6e9b536132ae8fcedd7b2776202578f9c1f16ff55a559120120ba'),'独立验收协议变化');
p=jsondecode(s);
end
