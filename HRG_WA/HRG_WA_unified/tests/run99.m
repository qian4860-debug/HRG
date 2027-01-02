function S=run99(dest,cache)
% #99 全数字链高裕度零三角 Guard + 冷启排空 8/8 零斜坡误报 + RTL 冻结 .hex 黄金向量验证主入口。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,cache=fullfile(tempdir,'wa99_cache');end
if ~isfolder(cache),mkdir(cache);end

t0=tic;
fprintf('\n=== [WA99 1/4] Track A+B: Cal + Multi-Seed + Cold-Flush Pareto Direction ===\n');
r1=verify99_cal_dir(dest,cache);

fprintf('\n=== [WA99 2/4] Track C: High-Headroom Hot H + Pole C + 8/8 Zero-Fls Ramps D ===\n');
r2=verify99_hot_pole(dest,cache);

fprintf('\n=== [WA99 3/4] Track D: Standalone + #86B 144+11 + Full-Chain Audit + .hex Export ===\n');
verify99_fixed(dest,[r1.traces, r2.traces]);

fprintf('\n=== [WA99 4/4] Full-Repo 133-SLX Strict Compilation & 128 Prior SHA-256 Immutability ===\n');
strict99(fileparts(dest),dest);

S=review99(dest,true);
fprintf('\n=== WA99 COMPLETE in %.1f s | ALL_CORE=%d ===\n',toc(t0),S.allCorePass);
end
