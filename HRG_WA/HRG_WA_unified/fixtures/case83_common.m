function s=case83_common(project,cache,sgn,delay)
% 静止 10.6° 的物理共模反例。sgn=±1 只选择回放，禁止送入读出。
if nargin<1||isempty(project),project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA83_pairs');end
if nargin<3,sgn=-1;end
if nargin<4,delay=0;end
assert(isscalar(sgn) && any(sgn==[-1 1]));
arm=(sgn+3)/2;
v=load(fullfile(cache,'common83_04.mat'));
s=case83_pair(project,cache,4,'phase',delay);
assert(isequal(s.splitTrue_mHz,v.split_mHz) && all(v.valid==20400) && ~any(v.clips,'all'));
cal=load(fullfile(cache,'pair83_04.mat'),'m');
s.az=v.traces(:,1,arm);s.s3=v.traces(:,2,arm);s.phi2=v.traces(:,3,arm);
s.rawAng=-(unwrap(s.az)-s.az(1))/(4*cal.m.B);
s.dataset='common83';s.kind='phase_common';s.caseId=4+arm;
s.df0True_mHz=v.cf0_mHz(:,arm); % 仅供离线评分
end
