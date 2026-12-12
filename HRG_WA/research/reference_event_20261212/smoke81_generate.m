function smoke81_generate(project,folder,workers)
% 第 81 号机电闭环开发集，非盲测。只改变 #80 物理脉冲组的初角与噪声种子。
% 复用原始 26 状态求解、PRL 和 Q12 驱动。估计器在本批只参与读出。
% 原程序固定读取输出目录的协议，因此在专用临时目录运行，并核对生成器。
if nargin<1 || isempty(project), project=fileparts(fileparts(fileparts(mfilename('fullpath')))); end
if nargin<2 || isempty(folder), folder=fileparts(mfilename('fullpath')); end
if nargin<3, workers=4; end
p80=fullfile(project,'research','guard_joint_rtl_20261210');
oldPath=path; restorePath=onCleanup(@()path(oldPath)); %#ok<NASGU>
addpath(p80);
fn=fullfile(p80,'timing80_sweep.m');
assert(strcmpi(which('timing80_sweep'),fn),'路径中存在其他同名生成器');
cfg=jsondecode(fileread(fullfile(p80,'timing80_protocol.json')));
sw=cfg.datasets_and_benchmarks.new_80_closed_loop_physical_sweeps;
sw.angles_deg=[10.60 15.00 55.60 60.00];
sw.blocks.b2_real_pulse.seed=[810201 810202];
cfg.datasets_and_benchmarks.new_80_closed_loop_physical_sweeps=sw;
tmp=tempname; mkdir(tmp);
save_json(fullfile(tmp,'timing80_protocol.json'),cfg);
if workers>0 && isempty(gcp('nocreate'))
    pool=parpool('Threads',workers);
    stopPool=onCleanup(@()delete(pool)); %#ok<NASGU>
end
timing80_sweep(project,tmp,workers,2);
p=fullfile(tmp,'timing80_b2_real_pulse');
m=jsondecode(fileread([p '.json']));
assert(isequal(m.seed(:)',[810201 810202 810203]) && numel(m.rows)==12);
assert(all([m.rows.valid]==sw.frames) && ~any([m.rows.clips],'all'),'出现失锁或削顶，暂停计分并检查原始输出 %s',tmp);
m.name='smoke81_pulse';
m.source='timing80_sweep / block 2, development only';
m.generator_sha256=smoke81_digest(fn);
m.protocol_sha256=smoke81_digest(fullfile(p80,'timing80_protocol.json'));
m.phase_seed=810299;
m.phase_sigma_rad=30e-6;
m.fs_Hz=1700;
% 与 timing80_sweep 的 MATLAB 正半值上取规则完全相同。将每帧 1 基网格编号
% 压缩成 [起始零基帧, 网格编号]，供独立相位通道使用，避免跨语言重算舍入。
t=(0:m.frames-1)'/m.fs_Hz;
v=round((46.5+0.5*t)*4)/4+1.5*(t>=3 & t<3.25)-1.5*(t>=7.25 & t<7.50);
g=round((v-46.5)*4)+1;
a=find([true;diff(g)~=0]);
m.grid_runs=[a-1 g(a)];
% 相位来自区间左端积分。噪声按端点共用，差分自然保留相邻区间相关性。
ix=(212:425:m.frames-1)';
ph=[0;cumsum(v*2*pi/(1000*m.fs_Hz))];
r=RandStream('mt19937ar','Seed',m.phase_seed);
m.endpoint_tick=ix;
m.endpoint_rad=ph(ix+1)+m.phase_sigma_rad*randn(r,numel(ix),1);
outfile=fullfile(folder,[m.name '.bin']);
copyfile([p '.bin'],outfile);
assert(strcmp(smoke81_digest(outfile),m.bin_sha256));
save_json(fullfile(folder,[m.name '.json']),m);
% 仅清理本函数生成的三个临时文件，保留正式波形和元数据。
delete([p '.bin'],[p '.json'],fullfile(tmp,'timing80_protocol.json'));
rmdir(tmp);
end

function save_json(file,value)
f=fopen(file,'w','n','UTF-8'); assert(f>=0);
done=onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(value,'PrettyPrint',true));
end
