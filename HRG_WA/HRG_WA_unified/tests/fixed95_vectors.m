function fixed95_vectors(dest,tag,words,F,variables)
% 以字段顺序保存 24 位二补码与十进制对照表。
% Shared CSV + two's complement 24-bit .hex, leftmost field first, no timestamps.
v=words.*(2.^F);
assert(all(v==round(v),'all')&&all(v>=-2^23 & v<2^23,'all'));
tab=array2table(v,'VariableNames',variables);
writetable(tab,fullfile(dest,['fixed95_' tag '.csv']));
f=fopen(fullfile(dest,['fixed95_' tag '.hex']),'wt');assert(f>=0);
guard=onCleanup(@()fclose(f));
fprintf(f,[repmat('%06X',1,size(words,2)) '\n'],mod(v',2^24));
end
