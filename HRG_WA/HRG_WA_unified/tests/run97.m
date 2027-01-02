function S=run97(dest,cache)
% #97 五轨全套 MATLAB + 零总线纯标量原生 Simulink 验证主入口。
% 顺序：P0-1 标定机理与泛化 -> P0-2 高温双速协同与跨方位/种子连续性 ->
%       P0-3 差模极点瞬变与慢漂分离 + 全温斜坡 -> P0-4 低速联合方向估计 ->
%       P1-5 全链定点寄存器饱和/峰值/逐拍复现 + 123 模型全仓严格审计 -> review97 汇总。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,cache=fullfile(tempdir,'wa97_cache');end
if ~isfolder(cache),mkdir(cache);end

t0=tic;
fprintf('\n=== [WA97 1/6] Track P0-1: Converter/Pilot IMD & Deg-15 Transfer ===\n');
r1=verify97_cal(dest,cache);

fprintf('\n=== [WA97 2/6] Track P0-2: Hot +85C Dual-Rate AP/EQ Continuity & Triplets ===\n');
r2=verify97_hot(dest,cache);

fprintf('\n=== [WA97 3/6] Track P0-3: Pole Transient vs Slow Drift 2x2 & Full Ramps ===\n');
r3=verify97_pole(dest,cache);

fprintf('\n=== [WA97 4/6] Track P0-4: Low-Speed Joint Direction Estimation ===\n');
r4=verify97_direction(dest,cache);

fprintf('\n=== [WA97 5/6] Track P1-5: Standalone + Closed-Loop Full-Chain Fixed-Point Audit ===\n');
allTraces=[r1.traces, r2.traces, r3.traces, r4.traces];
verify97_fixed(dest,allTraces);

fprintf('\n=== [WA97 6/6] Full-Repo 123-SLX Strict Compilation & SHA-256 Immutability Audit ===\n');
strict97(fileparts(dest),dest);

S=review97(dest,true);
fprintf('\n=== WA97 COMPLETE in %.1f s | structure=%d fixed=%d tracksPass=%d ===\n',...
    toc(t0),S.structure.pass,S.fixedPoint.pass,S.performancePass);
end
