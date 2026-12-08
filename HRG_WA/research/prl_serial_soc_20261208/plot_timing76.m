function plot_timing76(folder)
% 第76号四联总记分板绘图脚本（显式浅色出版主题、精确 OLS 480 帧速率、零文字遮挡）：
%   A. 首因 PRL vs 固定采样率数字 NCO vs 理想模拟 PLL 机理消融 (df0 = +200 mHz)
%   B. 宽温极端共模跨度 (-500..+1000 mHz) + 0.5 mHz/s 斜坡：10 s 静止误报与偶对称直流残差
%   C. 24 s 双模态同步连续热斜坡 36.5625° 静止 480 帧 OLS 速率对比 (prl_rate_only vs prl_joint_2term)
%   D. Artix-7 (xc7a100t) 单芯片综合收敛 (#75 旧核 vs #76 串行核) 与零总线原生对拍汇总
arguments
    folder (1,:) char = fileparts(mfilename('fullpath'))
end

sc76  = jsondecode(fileread(fullfile(folder, 'timing76_score.json')));
nat76 = jsondecode(fileread(fullfile(folder, 'timing76_native.json')));
rtl76 = jsondecode(fileread(fullfile(folder, 'timing76_soc_rtl_score.json')));
rtl75 = jsondecode(fileread(fullfile(fileparts(folder), 'ramp_full_rtl_20261208', 'timing75_soc_rtl_score.json')));
cal76 = sc76.block0_fit;

fig = figure('Visible', 'off', 'Color', 'w', 'Units', 'pixels', 'Position', [40 40 1600 1000]);
try theme(fig, 'light'); catch, end
tl = tiledlayout(fig, 2, 2, 'TileSpacing', 'compact', 'Padding', 'compact');
title(tl, '第76号实验总记分板：首因零 PLL 热漂免疫 (PRL+双项2φ)、Gyro 风格免总线原生模型与 Artix-7 单芯片收敛', ...
    'FontName', 'Microsoft YaHei', 'FontSize', 14, 'FontWeight', 'bold', 'Color', 'k');

% ==================== Panel A: 首因机理消融 (df0 = +200 mHz) ====================
axA = nexttile(tl, 1);
b3 = sc76.block3_ablation.rows;
angLbl = arrayfun(@(r) sprintf('%.4g°', r.angle), b3, 'UniformOutput', false);
valsA = [ ...
    abs([b3.fixed_6800_uncomp_urad_s]'), ...
    abs([b3.digital_nco_200mHz_fixFs_urad_s]'), ...
    abs([b3.prl_first_principles_urad_s]'), ...
    abs([b3.ideal_analog_pll_urad_s]')];
valsA = max(valsA, 0.02);
hb = bar(axA, valsA, 'grouped');
colsA = [0.80 0.22 0.20; 0.90 0.54 0.12; 0.10 0.56 0.34; 0.18 0.44 0.78];
for i = 1:4, hb(i).FaceColor = colsA(i, :); end
set(axA, 'Color', 'w', 'XColor', 'k', 'YColor', 'k', 'YScale', 'log', ...
    'XTick', 1:numel(b3), 'XTickLabel', angLbl, 'YLim', [0.03 1100], ...
    'FontName', 'Microsoft YaHei', 'FontSize', 10, 'Box', 'on');
grid(axA, 'on');
ylabel(axA, '|静止残差速率| (\murad/s，对数坐标)', 'FontName', 'Microsoft YaHei', 'FontSize', 10, 'Color', 'k');
title(axA, '(A) df_0 = +200 mHz 机理消融：数字 NCO 失正交 vs 首因 PRL', ...
    'FontName', 'Microsoft YaHei', 'FontSize', 11, 'FontWeight', 'bold', 'Color', 'k');
lgA = legend(axA, {'固定6800无补', '固定f_s数字NCO', '首因PRL(1370T_s)', '理想模拟PLL'}, ...
    'Location', 'northwest', 'FontName', 'Microsoft YaHei', 'FontSize', 8.8, 'NumColumns', 2);
set(lgA, 'Color', 'w', 'TextColor', 'k', 'EdgeColor', [0.7 0.7 0.7]);
for i = 1:4
    xEnd = hb(i).XEndPoints;
    yEnd = hb(i).YEndPoints;
    for j = 1:numel(xEnd)
        if i == 1, rawV = b3(j).fixed_6800_uncomp_urad_s;
        elseif i == 2, rawV = b3(j).digital_nco_200mHz_fixFs_urad_s;
        elseif i == 3, rawV = b3(j).prl_first_principles_urad_s;
        else, rawV = b3(j).ideal_analog_pll_urad_s;
        end
        text(axA, xEnd(j), yEnd(j) * 1.18, sprintf('%.1f', abs(rawV)), ...
            'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
            'FontSize', 8.5, 'FontWeight', 'bold', 'FontName', 'Microsoft YaHei', 'Color', colsA(i, :) * 0.78);
    end
end

% ==================== Panel B: 极端共模跨度 -500..+1000 mHz ====================
axB = nexttile(tl, 2);
s1 = sc76.block1_span_summary;
df0Vals = [-500 0 50 200 350 500 1000];
badRate = zeros(size(df0Vals));
badJoint = zeros(size(df0Vals));
evenJoint = zeros(size(df0Vals));
evenNoPrl = NaN;
for i = 1:numel(df0Vals)
    d0 = df0Vals(i);
    r1 = s1([s1.df0_mHz] == d0 & strcmp({s1.method}, 'prl_rate_only'));
    r2 = s1([s1.df0_mHz] == d0 & strcmp({s1.method}, 'prl_joint_2term'));
    badRate(i)  = r1.stat_10s_bad_4ang;
    badJoint(i) = r2.stat_10s_bad_4ang;
    evenJoint(i)= r2.max_abs_even_urad_s;
    if d0 == 500
        r0 = s1([s1.df0_mHz] == 500 & strcmp({s1.method}, 'no_prl_75_ref'));
        evenNoPrl = r0.max_abs_even_urad_s;
    end
end
set(axB, 'Color', 'w');
yyaxis(axB, 'left');
hbB = bar(axB, 1:numel(df0Vals), [badRate(:) + 1, badJoint(:) + 1], 'grouped');
hbB(1).FaceColor = [0.88 0.54 0.20];
hbB(2).FaceColor = [0.10 0.56 0.34];
set(axB, 'YScale', 'log', 'YLim', [0.7 4e5], 'YColor', 'k');
ylabel(axB, '4角10s静止误报帧数 + 1 (共68,000帧/档)', 'FontName', 'Microsoft YaHei', 'FontSize', 9.5, 'Color', 'k');
for i = 1:numel(df0Vals)
    text(axB, hbB(2).XEndPoints(i), (badJoint(i) + 1) * 1.28, sprintf('%d', badJoint(i)), ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
        'FontSize', 9, 'FontWeight', 'bold', 'Color', [0.05 0.42 0.22]);
end
yyaxis(axB, 'right');
plot(axB, 1:numel(df0Vals), evenJoint, '-o', 'Color', [0.14 0.36 0.80], 'LineWidth', 2.0, ...
    'MarkerFaceColor', [0.14 0.36 0.80], 'MarkerSize', 6);
ylabel(axB, 'max|偶对称残差| (\murad/s)', 'FontName', 'Microsoft YaHei', 'FontSize', 9.5, 'Color', [0.14 0.36 0.80]);
set(axB, 'YLim', [0 5.5], 'YColor', [0.14 0.36 0.80]);
xLblB = arrayfun(@(v) sprintf('%+d', v), df0Vals, 'UniformOutput', false);
set(axB, 'XTick', 1:numel(df0Vals), 'XTickLabel', xLblB, 'XColor', 'k', ...
    'FontName', 'Microsoft YaHei', 'FontSize', 9.5, 'Box', 'on');
xlabel(axB, '共模热频漂 df_0 (mHz，1500 mHz 跨度 \approx 3.2 °C)', 'FontName', 'Microsoft YaHei', 'FontSize', 9.5, 'Color', 'k');
grid(axB, 'on');
title(axB, sprintf('(B) 7档共模跨度：总误报 %d/476k (0.026%%)，+500mHz 无PRL=%.0f\\murad/s', ...
    sum(badJoint), evenNoPrl), 'FontName', 'Microsoft YaHei', 'FontSize', 10.8, 'FontWeight', 'bold', 'Color', 'k');
lgB = legend(axB, {'PRL仅速率补 (总133,663)', 'PRL+双项2φ (总125)', 'PRL+双项 max|even|'}, ...
    'Location', 'north', 'FontName', 'Microsoft YaHei', 'FontSize', 8.6);
set(lgB, 'Color', 'w', 'TextColor', 'k', 'EdgeColor', [0.7 0.7 0.7]);

% ==================== Panel C: 24 s 双模态同步连续热斜坡精确 OLS 480 帧速率 ====================
axC = nexttile(tl, 3);
meta2 = jsondecode(fileread(fullfile(folder, 'timing76_b2_dualramp.json')));
rows2 = meta2.rows;
j36 = find([rows2.angle] == 36.5625 & [rows2.polarity] == 0, 1);
nf2 = meta2.frames;
fp = fopen(fullfile(folder, 'timing76_b2_dualramp.bin'), 'r', 'ieee-le'); assert(fp >= 0);
gF = onCleanup(@() fclose(fp));
fseek(fp, (j36 - 1) * nf2 * 3 * 8, 'bof');
x3 = fread(fp, [nf2 3], 'double'); clear gF
rawAng = -unwrap(x3(:, 1)) / (4 * meta2.B);
t2 = (0:nf2-1)' / 1700;
spNodes = meta2.split_nodes_mHz(:);
nIdx = min(40, max(0, round(min(20, max(0, t2 - 2)) * 2))) + 1;
truth2 = spNodes(nIdx);
idxR = 213:425:nf2;
phR = [0; cumsum(truth2(1:end-1))] * (2 * pi / (1000 * 1700));
rngS = RandStream('mt19937ar', 'Seed', 760200);
valsR = phR(idxR) + 30e-6 * randn(rngS, numel(idxR), 1);
refF = nan(nf2, 1);
for k = 2:numel(idxR)
    refF(idxR(k):min(nf2, idxR(k)+424)) = (valsR(k) - valsR(k-1)) * 1700 * 1000 / (2 * pi * 425);
end
refV = double(isfinite(refF)); refIn = refF; refIn(~isfinite(refIn)) = 0;
[~, ~, ~, angRip, angJoint, ~] = split76_estimate(x3(:, 1), x3(:, 2), x3(:, 3), refIn, refV, rawAng, cal76, true, 1.2);
angRateOnly = angJoint + angRip;

% 精确 480 帧因果 OLS 斜率（与 check_timing66.window_rates 完全一致）
rRateOnly = causal_ols_rate(angRateOnly, 480, 1700) * 1e6;
rJoint    = causal_ols_rate(angJoint,    480, 1700) * 1e6;

slPlot = (2*1700+1):17:nf2;
plot(axC, t2(slPlot), rRateOnly(slPlot), '-', 'Color', [0.88 0.46 0.14], 'LineWidth', 1.3); hold(axC, 'on');
plot(axC, t2(slPlot), rJoint(slPlot),    '-', 'Color', [0.08 0.56 0.34], 'LineWidth', 1.6);
yline(axC,  4.0, '--', 'Color', [0.35 0.35 0.35], 'LineWidth', 1.0);
yline(axC, -4.0, '--', 'Color', [0.35 0.35 0.35], 'LineWidth', 1.0);
s2 = sc76.block2_dualramp_summary;
s2r = s2(strcmp({s2.method}, 'prl_rate_only'));
s2j = s2(strcmp({s2.method}, 'prl_joint_2term'));
set(axC, 'Color', 'w', 'XColor', 'k', 'YColor', 'k', 'XLim', [2 24], 'YLim', [-14 14], ...
    'FontName', 'Microsoft YaHei', 'FontSize', 9.5, 'Box', 'on');
grid(axC, 'on');
xlabel(axC, '时间 (s)  [df_0: 0\rightarrow+400 mHz (+20 mHz/s) 与 \Deltaf: 45\leftrightarrow55 mHz (\pm1.0 mHz/s) 同步演进]', ...
    'FontName', 'Microsoft YaHei', 'FontSize', 9.0, 'Color', 'k');
ylabel(axC, '36.5625° 静止 480 帧 OLS 速率 (\murad/s)', 'FontName', 'Microsoft YaHei', 'FontSize', 9.5, 'Color', 'k');
title(axC, sprintf('(C) 24 s 双模态同步斜坡：22 s 误报 %d \\rightarrow %d (降 %.1f\\times，0 反向)', ...
    s2r.stat_22s_bad_4ang, s2j.stat_22s_bad_4ang, s2r.stat_22s_bad_4ang / max(1, s2j.stat_22s_bad_4ang)), ...
    'FontName', 'Microsoft YaHei', 'FontSize', 10.8, 'FontWeight', 'bold', 'Color', 'k');
lgC = legend(axC, {'PRL仅速率补 (480帧OLS)', 'PRL+双项2φ (480帧OLS)', '\pm4 \murad/s 参考线'}, ...
    'Location', 'northwest', 'FontName', 'Microsoft YaHei', 'FontSize', 8.6);
set(lgC, 'Color', 'w', 'TextColor', 'k', 'EdgeColor', [0.7 0.7 0.7]);
text(axC, 23.6, -12.6, sprintf('Stat=%s | All5=%s | Quad=%s | MAE=%.4f mHz', ...
    s2j.stat_tail, s2j.all5_pass, s2j.quad_pass, s2j.obs_mae_mHz), ...
    'HorizontalAlignment', 'right', 'FontName', 'Microsoft YaHei', 'FontSize', 8.8, 'Color', 'k', ...
    'BackgroundColor', [0.94 0.99 0.96], 'EdgeColor', [0.16 0.55 0.34]);

% ==================== Panel D: Artix-7 单芯片收敛与三方验证汇总 ====================
axD = nexttile(tl, 4);
s75 = rtl75.full_chip_synthesis;
s76 = rtl76.full_chip_serial_synthesis;
lutCap = 63400; dspCap = 240; ffCap = 126800; bramCap = 135;
pct75 = [s75.slice_luts/lutCap*100, s75.dsps/dspCap*100, s75.slice_registers/ffCap*100, s75.block_ram_tile/bramCap*100];
pct76 = [s76.slice_luts/lutCap*100, s76.dsps/dspCap*100, s76.slice_registers/ffCap*100, s76.block_ram_tile/bramCap*100];
hbD = bar(axD, 1:4, [pct75(:), pct76(:)], 'grouped');
hbD(1).FaceColor = [0.80 0.22 0.20];
hbD(2).FaceColor = [0.10 0.56 0.34];
yline(axD, 100, '--r', 'xc7a100t 100% 芯片上限', 'FontName', 'Microsoft YaHei', ...
    'FontSize', 8.8, 'LineWidth', 1.3, 'LabelHorizontalAlignment', 'right');
set(axD, 'Color', 'w', 'XColor', 'k', 'YColor', 'k', 'YScale', 'log', 'YLim', [0.18 3200], ...
    'XTick', 1:4, 'XTickLabel', {'Slice LUT', 'DSP48E1', 'Slice FF', 'BRAM Tile'}, ...
    'FontName', 'Microsoft YaHei', 'FontSize', 9.5, 'Box', 'on');
grid(axD, 'on');
ylabel(axD, 'Artix-7 xc7a100t 占比 (%，对数坐标)', 'FontName', 'Microsoft YaHei', 'FontSize', 9.5, 'Color', 'k');
title(axD, sprintf('(D) Artix-7 整机综合收敛：LUT %.1f\\times 暴降，WNS %.0f \\rightarrow %+.1f ns', ...
    s75.slice_luts / s76.slice_luts, s75.wns_ns, s76.wns_ns), ...
    'FontName', 'Microsoft YaHei', 'FontSize', 10.8, 'FontWeight', 'bold', 'Color', 'k');
lgD = legend(axD, {sprintf('#75 旧单拍核 (%d LUT, WNS %.0fns)', s75.slice_luts, s75.wns_ns), ...
                   sprintf('#76 串行单芯片 (%d LUT, WNS %+.1fns)', s76.slice_luts, s76.wns_ns)}, ...
    'Location', 'northeast', 'FontName', 'Microsoft YaHei', 'FontSize', 8.6);
set(lgD, 'Color', 'w', 'TextColor', 'k', 'EdgeColor', [0.7 0.7 0.7]);
raw75 = [s75.slice_luts, s75.dsps, s75.slice_registers, s75.block_ram_tile];
raw76 = [s76.slice_luts, s76.dsps, s76.slice_registers, s76.block_ram_tile];
for i = 1:4
    text(axD, hbD(1).XEndPoints(i), pct75(i) * 1.22, sprintf('%d', raw75(i)), ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
        'FontSize', 8.5, 'FontWeight', 'bold', 'Color', [0.68 0.14 0.14]);
    text(axD, hbD(2).XEndPoints(i), pct76(i) * 1.22, sprintf('%d', raw76(i)), ...
        'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
        'FontSize', 8.8, 'FontWeight', 'bold', 'Color', [0.05 0.42 0.22]);
end
badge = sprintf([ ...
    'RTL xsim: obs\\_v4 81.6k帧=0差 | Mode0 旧核回归=0比特差 | Mode1(+500mHz)=0差\n' ...
    '免总线原生: wa76 (%d块, 163.2k帧 eF=%.1e) + def12 (%d块, 32k拍=0差)'], ...
    nat76.obs_model.audit.blocks_checked, max([nat76.obs_model.cases.max_err_held_mHz]), ...
    nat76.def12_model.audit.blocks_checked);
text(axD, 2.5, 0.23, badge, 'HorizontalAlignment', 'center', 'VerticalAlignment', 'bottom', ...
    'FontName', 'Microsoft YaHei', 'FontSize', 8.4, 'Color', 'k', ...
    'BackgroundColor', [0.95 0.98 1.0], 'EdgeColor', [0.18 0.44 0.78]);

outPng = fullfile(folder, 'timing76_scoreboard.png');
exportgraphics(fig, outPng, 'Resolution', 180, 'BackgroundColor', 'white');
close(fig);
fprintf('Saved %s\n', outPng);
end

function r = causal_ols_rate(theta, W, HZ)
% 严格因果 W 帧滑窗最小二乘斜率 (rad/s)
N = numel(theta);
r = nan(N, 1);
u = (0:W-1)' - (W - 1) / 2;
w = flipud(u) / (sum(u.^2) / HZ);
convV = conv(theta, w, 'valid');
r(W:end) = convV;
end
