function [slx,mat]=quick82_readout(row,delay,preferIQ,project)
% 第 82 号读出例程。默认 10.6° 正反低速，延迟 1 帧。输出为离线命名轨迹。
% 例 quick82_readout(5,20,1) 运行 15°、延迟 20 帧、强观测区优先使用 I/Q。
here=fileparts(mfilename('fullpath'));
if nargin<1 || isempty(row), row=2; end
if nargin<2 || isempty(delay), delay=1; end
if nargin<3 || isempty(preferIQ), preferIQ=0; end
if nargin<4 || isempty(project), project=fileparts(fileparts(here)); end
prev=path; restore=onCleanup(@()path(prev));
old=fullfile(project,'research','reference_event_20261212'); addpath(old);
assert(isscalar(preferIQ) && ismember(preferIQ,[0 1]));
if ~isfile(fullfile(old,'smoke81_pulse.bin')), smoke81_generate(project,old,0); end
s=smoke81_case(project,old,row,delay);
s.cal.preferIQ=preferIQ;
mat=traces82(s,@split82_estimate); slx=traces82(s,@sim82_readout);
assert(isequal(double(mat.directionPublished),slx.directionPublished));
assert(max(abs(mat.held-slx.held))<1e-9 && max(abs(mat.corrAng-slx.corrAng))<1e-11);
fprintf('row %d, delay %d, packet count %d, last continuous angle tick %d\n',...
    row,delay,nnz(slx.accepted),slx.lastTick(end));
end
