function report=generate83_common(project,cache,outfile)
% 对第 4 行静止弱角的参考异常附加独立共模挑战，结果文件和主配对试验分开。
if nargin<1||isempty(project),project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA83_pairs');end
if nargin<3,outfile=fullfile(fileparts(mfilename('fullpath')),'common83_evidence.json');end
assert(isfile(fullfile(cache,'pair83_04.mat')),'请先生成原始配对试验的第 4 行');
generate83_pairs(project,cache,0,1,'common');
report=verify83_common(project,cache,outfile);
end
