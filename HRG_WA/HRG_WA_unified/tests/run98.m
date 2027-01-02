function S=run98(dest,cache)
% #98 全数字链定点化（Carrier+Bridge+Guard+Motion）+ 切比雪夫-洛巴托标定 + 帕累托 C2 方向验证主入口。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,cache=fullfile(tempdir,'wa98_cache');end
if ~isfolder(cache),mkdir(cache);end

t0=tic;
fprintf('\n=== [WA98 1/4] Track A+B: Chebyshev-Lobatto Cal + Multi-Seed + Pareto C2 Direction ===\n');
r1=verify98_cal_dir(dest,cache);

fprintf('\n=== [WA98 2/4] Track C: All-Fixed-Point Hot H + Pole C + Full Ramps D ===\n');
r2=verify98_hot_pole(dest,cache);

fprintf('\n=== [WA98 3/4] Track D: Standalone + #86B 144+11 Regression + Full-Chain Fixed-Point Audit ===\n');
verify98_fixed(dest,[r1.traces, r2.traces]);

fprintf('\n=== [WA98 4/4] Full-Repo 128-SLX Strict Compilation & 123 Prior SHA-256 Immutability Audit ===\n');
strict98(fileparts(dest),dest);

S=review98(dest,true);
fprintf('\n=== WA98 COMPLETE in %.1f s | structure=%d fixed=%d T_cal=%d T_hot=%d T_dir=%d ===\n',...
    toc(t0),S.structure.pass,S.fixedPoint.pass,S.T1_cal.pass,S.T2_hot.pass,S.T4_direction.pass);
end
