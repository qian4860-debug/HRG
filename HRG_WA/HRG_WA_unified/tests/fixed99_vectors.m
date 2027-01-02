function fixed99_vectors(dest,tag,words,F,variables,bits)
% 以字段顺序导出 24 位或 32 位有符号二补码 .hex 与十进制整数 .csv 黄金对拍向量（承接 #95 规范）。
if nargin<6, bits=32; end
assert(bits==24 || bits==32);
v=round(words.*(2.^F));
assert(all(abs(words.*(2.^F) - v) < 1e-6,'all'),'Non-integer fixed-point word in %s',tag);
lo=-2^(bits-1); hi=2^(bits-1)-1;
assert(all(v>=lo & v<=hi,'all'),'Word out of signed %d-bit range in %s',bits,tag);
tab=array2table(v,'VariableNames',variables);
writetable(tab,fullfile(dest,['fixed99_' tag '.csv']));
f=fopen(fullfile(dest,['fixed99_' tag '.hex']),'wt'); assert(f>=0);
guard=onCleanup(@()fclose(f));
fmt=sprintf('%%0%dX',bits/4);
fprintf(f,[repmat(fmt,1,size(words,2)) '\n'],mod(v',2^bits));
end
