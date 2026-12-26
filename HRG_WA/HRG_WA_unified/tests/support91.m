function [supported,measured]=support91(id)
% 按被测件编号查询独立验收记录。即使错误加载另一张补偿表也按本机资格限制发布。
T=readtable(fullfile(fileparts(mfilename('fullpath')),'ring91.csv'));
row=2;if ismember(id,28:31),row=1;elseif ismember(id,[32 33]),row=3;end
measured=T.estSplit_mHz(row);supported=double(abs(measured-50)<=6);
end
