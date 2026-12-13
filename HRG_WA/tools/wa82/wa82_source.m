function file=wa82_source(model)
% 每个变体以自己的原生标量 SLX 为拓扑源，禁止借用上一实验的模型覆盖下一实验。
here=fileparts(mfilename('fullpath'));
list=readlines(fullfile(here,'models82.lst'),'EmptyLineRule','skip');
match=endsWith(list,['/' model '.slx']);
assert(nnz(match)==1,'无唯一的标量原图 %s。自定义变体需先登记原图。',model);
file=fullfile(fileparts(fileparts(here)),strrep(char(list(match)),'/',filesep));
assert(isfile(file),'未找到 %s，请从同一次提交恢复该标量原图。',file);
end
