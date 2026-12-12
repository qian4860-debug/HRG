function [Y,s]=quick81(row,delay,project,preferIQ)
% quick81() 运行一条新物理脉冲轨迹，同时调用 MATLAB 和磁盘 SLX 并校验。
% quick81(2,1) 在 10.6° 观察断点，quick81(5,0) 在 15° 观察持续输出。
% quick81(5,0,[],1) 切换到强观测优先使用 I/Q 的实验配置。
% 新克隆若没有本地缓存，仅生成新开发集，无需 7 个历史 .bin 文件。
here=fileparts(mfilename('fullpath'));
if nargin<1 || isempty(row), row=2; end
if nargin<2 || isempty(delay), delay=1; end
if nargin<3 || isempty(project), project=fileparts(fileparts(here)); end
if nargin<4, preferIQ=0; end
assert(isscalar(preferIQ) && ismember(preferIQ,[0 1]));
if ~isfile(fullfile(here,'smoke81_pulse.bin'))
    smoke81_generate(project,here,0);
end
s=smoke81_case(project,here,row,delay); s.cal.preferIQ=preferIQ;
x=run81(s); Y=sim81_native(s);
e=max(abs(Y-x));
assert(~any(e([2 7:9 13:20 22:25])) && max(e([1 3:6 10 21]))<1e-9 && max(e(11:12))<1e-7);
p=Y(:,24)>=3400;
fprintf('angle=%.3f deg, delay=%d frames, post-ready=%d/%d, post-continuous=%d/%d, final-tick=%d\n',...
    s.angle,s.delay,nnz(p & Y(:,2)),nnz(p),nnz(p & Y(:,18)),nnz(p),Y(end,23));
fprintf('motion hit=%d/%d, wrong sign=%d, static-track reports=%d\n',...
    nnz(s.rateTrue~=0 & Y(:,22)==sign(s.rateTrue)),nnz(s.rateTrue),...
    nnz(s.rateTrue~=0 & Y(:,22)==-sign(s.rateTrue)),nnz(p & s.pol==0 & Y(:,19)));
end
