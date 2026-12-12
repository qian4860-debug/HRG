function s=smoke81_case(project,folder,row,delay)
% 从新物理波形构造与历史回放相同的标量接口。时间戳随物理相位固定，
% 延迟只作用于到达帧，速度真值不送入读出算法。运行前先执行 smoke81_generate。
if nargin<1 || isempty(project), project=fileparts(fileparts(fileparts(mfilename('fullpath')))); end
if nargin<2 || isempty(folder), folder=fileparts(mfilename('fullpath')); end
if nargin<3, row=1; end
if nargin<4, delay=0; end
p=fullfile(folder,'smoke81_pulse');
m=jsondecode(fileread([p '.json']));
assert(isfile([p '.bin']),'本机缺物理波形，先执行 smoke81_generate(project,folder)');
assert(strcmp(m.bin_sha256,smoke81_digest([p '.bin'])),'新脉冲组波形与元数据不符');
fd=fopen([p '.bin'],'r','ieee-le'); assert(fd>=0);
done=onCleanup(@()fclose(fd)); %#ok<NASGU>
data=reshape(fread(fd,inf,'*double'),[m.frames,3,numel(m.rows)]);
w.cal=jsondecode(fileread(fullfile(project,'research','prl_serial_soc_20261208','timing76_fit.json')));
w.hz=m.fs_Hz; w.edges=m.motion_segments_s(:)*w.hz; w.profile=m.motion_profile_mrad_s(:);
% 借用 b2 的数据布局，不读取 b2 原有波形和参考。
ev=struct('kind','clean','event',0,'amp',0);
w.sets(6)=struct('name',m.name,'meta',m,'caseIds',1,'events',ev,...
    'ix',m.endpoint_tick(:),'phase',m.endpoint_rad(:),'data',data);
s=load81_replay(w,'b2',1,row,delay);
assert(isequal(s.dataset,'smoke81_pulse') && nnz(s.refStrobe)==47);
end
