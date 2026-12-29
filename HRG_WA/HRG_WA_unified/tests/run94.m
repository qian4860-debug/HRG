function out = run94(rebuild)
% 第94号实验全流程一键复现脚本（独立 cache 目录避免污染 Git 工作区）。
if nargin < 1, rebuild = false; end
dest = fileparts(mfilename('fullpath'));
root = fileparts(dest);
project = fileparts(root);
addpath(genpath(root));

cDir = fullfile(tempdir, 'wa94_slprj');
if ~isfolder(cDir), mkdir(cDir); end
Simulink.fileGenControl('set', 'CacheFolder', cDir, 'CodeGenFolder', cDir, 'createDir', true);

if rebuild
    build94_dac();
    build94_mainpilot();
    build94_direction();
    build94_carrier(200);
    build94_nav(200);
end

fprintf('\n>>> [1/5] Track 94-A: DAC Anti-Windup & Real Converter Closed-Loop Matrix\n');
out.dac = verify94_dac(dest, project);

fprintf('\n>>> [2/5] Track 94-B: Main-Chain Out-of-Band Dual-Tone Pilot & g7-g10 Closed-Loop\n');
out.pilot = verify94_mainpilot(dest, project);

fprintf('\n>>> [3/5] Track 94-C: Decoupled Page-CUSUM Direction + 8.6s Carrier + #86B Holdout\n');
out.dir = verify94_direction(dest, project);

fprintf('\n>>> [4/5] End-to-End 76-Port Linked Verification (WA94_Nav_N200)\n');
out.link = link94(dest, project, [50 100]);

fprintf('\n>>> [5/5] Full 105-Model Strict Audit & Protocol Gate Review\n');
out.strict = strict94(root, dest);
out.summary = review94(dest);
end
