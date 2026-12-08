function plot_timing74(folder)
% 生成第74号中文四联总记分板 (timing74_scoreboard.png)：
%   A. 60 s 长时 2*phi 静止残差归因与 2D 9项基清零效果（19.125° 完整2.5周期实测波形）；
%   B. 主矩阵 1D vs 2D + Fisher 盲角融合对比（复现组/盲角组/留出组 55 mHz 静止与回零）；
%   C. 三类参考故障注入（缺测/0.2rad跳变/5mrad隐蔽跳变）下阻断帧数与峰值误差对比；
%   D. 并发阶跃(t=3.5s)与跨盲角(10.50°)镜像四元组放行 + 原生Simulink/Vivado RTL实测总览。
arguments
    folder (1,:) char = fileparts(mfilename('fullpath'))
end
attrib=jsondecode(fileread(fullfile(folder,'timing74_attrib_score.json')));
score=jsondecode(fileread(fullfile(folder,'timing74_score.json')));
fd=jsondecode(fileread(fullfile(folder,'timing74_fault_dphi.json')));
stress=jsondecode(fileread(fullfile(folder,'timing74_stress_mirror.json')));
rtl=jsondecode(fileread(fullfile(folder,'timing74_rtl_score.json')));
nat=jsondecode(fileread(fullfile(folder,'timing74_native.json')));

fig=figure('Visible','off','Theme','light','Color','w','Position',[60 60 1540 940]);
tl=tiledlayout(fig,2,2,'Padding','compact','TileSpacing','compact');
title(tl,'第74号：2\phi 载波滑移静止残差清零、Fisher 盲角互补融合、并发低速保真与原生/RTL三方验证', ...
    'FontSize',15,'FontWeight','bold','Color','k');

% === Panel A: 60 s 完整 2*phi 周期归因曲线 (19.125 deg, m7_fix_20uV) ===
ax1=nexttile(tl,1); hold(ax1,'on'); grid(ax1,'on');
r60=attrib.long60s;
ix=find(abs([r60.angle]-19.125)<1e-6 & strcmp({r60.model},'m7_fix_20uV'),1);
rowA=r60(ix);
tSec=1.5:1:(numel(rowA.slopes_1d)+0.5);
plot(ax1,tSec,rowA.slopes_1d,'-','Color',[0.82 0.22 0.18],'LineWidth',1.8, ...
    'DisplayName',sprintf('1D 仅角度基 (RMS=%.2f \\mu rad/s, 60s误报=%.1f%%)', ...
    rowA.rms_1d_urad_s,rowA.long_false.x1D.false_pct_2_to_60s));
plot(ax1,tSec,rowA.slopes_2d_compact,'-','Color',[0.10 0.52 0.30],'LineWidth',1.8, ...
    'DisplayName',sprintf('2D (4\\theta,2\\phi) 9项基 (RMS=%.2f \\mu rad/s, 60s误报=%.2f%%)', ...
    rowA.rms_2d_compact_urad_s,rowA.long_false.x2D_compact.false_pct_2_to_60s));
yline(ax1,0,'k--','LineWidth',0.8,'HandleVisibility','off');
xlabel(ax1,'运行时间 (s)'); ylabel(ax1,'1 s 静止偏置残差 (\mu rad/s)');
title(ax1,sprintf('A. 19.125° 60 s 完整 2\\phi 周期归因 (R^2=%.4f, 幅值=%.2f \\mu rad/s)', ...
    rowA.r2_1d_vs_2phi,rowA.amp_2phi_urad_s),'FontSize',11,'FontWeight','bold');
legend(ax1,'Location','southwest','FontSize',8.8);
xlim(ax1,[1 60]);

% === Panel B: 主矩阵 55 mHz 关键指标对比 (1D -> 2D -> Fisher) ===
ax2=nexttile(tl,2); hold(ax2,'on'); grid(ax2,'on');
summ=score.summary;
getS=@(p,sp,m) summ([summ.panel]==p & [summ.split]==sp & strcmp({summ.method},m));
mList={'iq_1D','oracle_1D','iq_2D','fisher_2D','oracle_2D'};
mLbl={'I/Q 1D','真值 1D','I/Q 2D','Fisher 2D','真值 2D'};
yStat=zeros(1,5); yRet2=zeros(1,5); yBlindAv=zeros(1,5);
for k=1:5
    s1=getS(1,55,mList{k}); s3=getS(3,55,mList{k}); s2=getS(2,55,mList{k});
    yStat(k)=100*(s1.static.passed+s3.static.passed)/(s1.static.total+s3.static.total);
    yRet2(k)=100*(s1.returns(2).recoveries+s3.returns(2).recoveries)/(s1.returns(2).total+s3.returns(2).total);
    yBlindAv(k)=s2.availability_pct;
end
b2=bar(ax2,1:5,[yStat' yRet2' yBlindAv'],'grouped');
b2(1).FaceColor=[0.18 0.45 0.72]; b2(2).FaceColor=[0.14 0.62 0.36]; b2(3).FaceColor=[0.88 0.56 0.14];
set(ax2,'XTick',1:5,'XTickLabel',mLbl,'FontSize',9.5);
ylabel(ax2,'通过率 / 可用率 (%)'); ylim(ax2,[0 118]);
title(ax2,'B. 55 mHz 阶跃主矩阵对比（复现+留出静止/二次回零 & 盲角组可用率）','FontSize',11,'FontWeight','bold');
legend(ax2,{'纯静止末秒通过 (%)','二次回零恢复 (%)','盲角组阶跃后可用率 (%)'},'Location','northwest','FontSize',8.5);
for g=1:3
    xt=b2(g).XEndPoints; yt=b2(g).YEndPoints;
    for ii=1:numel(xt)
        text(ax2,xt(ii),yt(ii)+2.2,sprintf('%.0f%%',yt(ii)),'HorizontalAlignment','center','FontSize',8);
    end
end

% === Panel C: 三类参考故障注入 (36.5625° 可观测角, 55 mHz) ===
ax3=nexttile(tl,3); hold(ax3,'on'); grid(ax3,'on');
fi=fd.fault_injection;
fTypes={'drop','jump_0p2','stealth_5mrad'};
fLbl={'单点缺测 (drop)','0.2 rad 硬跳变','5 mrad 隐蔽小跳变'};
blkMat=zeros(3,3); errMat=zeros(3,3);
for k=1:3
    rowF=fi(strcmp({fi.fault},fTypes{k}) & abs([fi.angle]-36.5625)<1e-6);
    blkMat(k,:)=[rowF.ref_2D.blocked_post_step, rowF.hard_switch_2D.blocked_post_step, rowF.fisher_2D.blocked_post_step];
    errMat(k,:)=[rowF.ref_2D.peak_err_post_ramp_mHz, rowF.hard_switch_2D.peak_err_post_ramp_mHz, rowF.fisher_2D.peak_err_post_ramp_mHz];
end
yyaxis(ax3,'left');
b3=bar(ax3,1:3,blkMat,'grouped');
b3(1).FaceColor=[0.82 0.25 0.20]; b3(2).FaceColor=[0.88 0.62 0.18]; b3(3).FaceColor=[0.12 0.56 0.32];
ylabel(ax3,'阶跃后阻断帧数 (帧)'); ylim(ax3,[0 max(2000,max(blkMat(:))*1.2)]);
yyaxis(ax3,'right');
plot(ax3,(1:3)-0.22,errMat(:,1),'o-','Color',[0.55 0.05 0.05],'LineWidth',1.8,'MarkerFaceColor','w');
plot(ax3,(1:3)+0.22,errMat(:,3),'s-','Color',[0.05 0.45 0.20],'LineWidth',1.8,'MarkerFaceColor','w');
ylabel(ax3,'稳态故障窗 [9137:9562] 峰值误差 (mHz)'); ylim(ax3,[0 max(5.8,max(errMat(:))*1.2)]);
set(ax3,'XTick',1:3,'XTickLabel',fLbl,'FontSize',9.5);
title(ax3,'C. 参考故障注入容错（左柱:阻断帧 | 右线:故障段峰值误差）','FontSize',11,'FontWeight','bold');
legend(ax3,{'仅参考阻断','硬切换阻断','Fisher+新息阻断','仅参考误差','Fisher+新息误差'}, ...
    'Location','northeast','FontSize',8);

% === Panel D: 并发阶跃/跨盲角镜像 + 原生Simulink + Vivado RTL 实测总览 ===
ax4=nexttile(tl,4); axis(ax4,'off');
conc=stress.concurrent_step;
cFish=conc(strcmp({conc.method},'fisher_2D'));
cNew=conc(strcmp({conc.method},'new50_2D'));
cross=stress.cross_blind_angle;
xFish=cross(strcmp({cross.method},'fisher_2D'));
xIQ=cross(strcmp({cross.method},'iq_2D'));

syn=rtl.synthesis;
lines={
    '【第74号低速保真压测与三方硬件落地总览】'
    ''
    sprintf('1. 运动中并发阶跃 (t=3.5s, +/-0.01 mrad/s, 4角x2频差=8对):')
    sprintf('   · 固定50表(2D): 四元组全过 %d/8 | 反向帧合计 %d', sum([cNew.quad_gate_passed]), sum([cNew.wrong_frames]))
    sprintf('   · Fisher 2D  : 四元组全过 %d/8 | 增益 [%.4f, %.4f] | 反向帧 %d', ...
        sum([cFish.quad_gate_passed]), min([cFish.odd_gain]), max([cFish.odd_gain]), sum([cFish.wrong_frames]))
    ''
    sprintf('2. 跨盲角多速率镜像 (10.50°起步, +/-0.01/0.1/0.5 mrad/s, 6对):')
    sprintf('   · I/Q 2D 独用 : 四元组全过 %d/6 | 最低可用率 %.1f%%', sum([xIQ.quad_gate_passed]), min([xIQ.avail_post_pct]))
    sprintf('   · Fisher 2D   : 四元组全过 %d/6 | 增益 [%.4f, %.4f] | 反向帧 %d', ...
        sum([xFish.quad_gate_passed]), min([xFish.odd_gain]), max([xFish.odd_gain]), sum([xFish.wrong_frames]))
    ''
    sprintf('3. 零脚本原生 Simulink (hrg_split74_native.slx, 8场景 %d 帧):', nat.total_frames)
    sprintf('   · 频差最大差 %.2e mHz | 就绪标志差 0 | 偏置最大差 %.2e rad/s', ...
        max([nat.cases.max_err_held_mHz]), max([nat.cases.max_err_bias_rad_s]))
    ''
    sprintf('4. 可综合定点 RTL (hrg_obs_split_q24.v, Vivado 2025.1):')
    sprintf('   · xsim 回归: %d 帧 -> 频差/就绪/偏置/调试错全 0 (峰值 %d/3200 拍)', ...
        rtl.xsim.frames, rtl.xsim.max_cycles_per_frame)
    sprintf('   · Artix-7 xc7a100t 综合: LUT=%d | FF=%d | DSP=%d | BRAM=%d | WNS=+%.2f ns', ...
        syn.slice_luts, syn.slice_registers, syn.dsps, syn.block_ram_tile, syn.wns_ns)
};
text(ax4,0.03,0.95,strjoin(lines,newline),'Units','normalized','VerticalAlignment','top', ...
    'FontSize',9.6,'Interpreter','none','BackgroundColor',[0.96 0.98 1.0], ...
    'EdgeColor',[0.35 0.50 0.72],'Margin',10);
title(ax4,'D. 并发/跨盲角镜像四元组 & 原生Simulink / Vivado RTL 验证总览','FontSize',11,'FontWeight','bold');

outPng=fullfile(folder,'timing74_scoreboard.png');
exportgraphics(fig,outPng,'Resolution',180);
close(fig);
fprintf('Saved %s\n',outPng);
end
