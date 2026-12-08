function plot_timing75(folder)
% 第75号中文四联总记分板 (timing75_scoreboard.png)：
%   A. 24 s 双向 ±1.0 mHz/s 连续热斜坡动态跟踪滞后对比（箱式 -0.12 mHz 滞后 vs 线性趋势 0 滞后）；
%   B. 三档连续热斜坡 (0.2 / 0.5 / ±1.0 mHz/s) 全 22 s 静止误报帧数与五段全通对比；
%   C. 共模热频漂 df0 (0 / +50 / +200 mHz) 耦合 +0.5 mHz/s 斜坡下的 2*phi 抑制与四元组低速保真；
%   D. 9.375° 残差拆解 + 零脚本原生 Simulink + 单芯片统一 RTL (hrg_five_wa_top) 26状态闭环与 Artix-7 整机综合总览。
arguments
    folder (1,:) char = fileparts(mfilename('fullpath'))
end
sc=jsondecode(fileread(fullfile(folder,'timing75_score.json')));
soc=jsondecode(fileread(fullfile(folder,'timing75_soc_rtl_score.json')));
nat=jsondecode(fileread(fullfile(folder,'timing75_native.json')));

fig=figure('Visible','off','Theme','light','Color','w','Position',[60 60 1560 950]);
tl=tiledlayout(fig,2,2,'Padding','compact','TileSpacing','compact');
title(tl,'第75号：连续热斜坡零滞后跟踪、共模热频漂耦合、9.375° 归因与单芯片统一 RTL 26状态闭环验证', ...
    'FontSize',14.5,'FontWeight','bold','Color','k');

% === Panel A: 三档斜坡动态跟踪滞后对比 (上坡 vs 下坡) ===
ax1=nexttile(tl,1); hold(ax1,'on'); grid(ax1,'on');
rs=sc.ramp_summary;
profs={'ramp_0p2','ramp_0p5','ramp_1p0_tri'};
pLbl={'+0.2 mHz/s','+0.5 mHz/s','±1.0 mHz/s (上坡)','±1.0 mHz/s (下坡)'};
lagBox=zeros(1,4); lagLin=zeros(1,4);
for k=1:3
    rb=rs(strcmp({rs.profile},profs{k}) & strcmp({rs.method},'fisher_2D_box'));
    rl=rs(strcmp({rs.profile},profs{k}) & strcmp({rs.method},'fisher_2D_lin'));
    lagBox(k)=abs(rb.obs_mean_lag_up_mHz);
    lagLin(k)=abs(rl.obs_mean_lag_up_mHz);
    if k==3
        lagBox(4)=abs(rb.obs_mean_lag_dn_mHz);
        lagLin(4)=abs(rl.obs_mean_lag_dn_mHz);
    end
end
b1=bar(ax1,1:4,[lagBox' lagLin'],'grouped');
b1(1).FaceColor=[0.84 0.34 0.20]; b1(2).FaceColor=[0.12 0.56 0.34];
set(ax1,'XTick',1:4,'XTickLabel',pLbl,'FontSize',9.2);
ylabel(ax1,'平均动态跟踪滞后 |lag| (mHz)'); ylim(ax1,[0 max(0.16,max(lagBox)*1.28)]);
title(ax1,'A. 连续热斜坡动态跟踪滞后（箱式 408 帧 vs 零斜坡滞后线性趋势）','FontSize',11,'FontWeight','bold');
legend(ax1,{'Fisher 2D 箱式 (理论 0.12·R)','Fisher 2D 线性趋势 (理论 0 滞后)'},'Location','northwest','FontSize',8.8);
for g=1:2
    xt=b1(g).XEndPoints; yt=b1(g).YEndPoints;
    for ii=1:numel(xt)
        text(ax1,xt(ii),yt(ii)+0.004,sprintf('%.3f',yt(ii)),'HorizontalAlignment','center','FontSize',8.2);
    end
end

% === Panel B: 连续热斜坡全 22 s 静止误报帧数 (4角累计, 总 149,600 帧) ===
ax2=nexttile(tl,2); hold(ax2,'on'); grid(ax2,'on');
mList={'new50_2D','fisher_2D_box','fisher_2D_lin','oracle_2D'};
mLbl={'固定50表','Fisher箱式','Fisher线性','真值上限'};
badMat=zeros(3,4);
for p=1:3
    for m=1:4
        rr=rs(strcmp({rs.profile},profs{p}) & strcmp({rs.method},mList{m}));
        badMat(p,m)=rr.full22s_static_bad_total;
    end
end
b2=bar(ax2,1:3,badMat+1,'grouped'); % +1 以适配对数纵轴展示 0
set(ax2,'YScale','log','XTick',1:3,'XTickLabel',{'+0.2 mHz/s','+0.5 mHz/s','±1.0 mHz/s 三角'},'FontSize',9.5);
b2(1).FaceColor=[0.78 0.22 0.18]; b2(2).FaceColor=[0.88 0.58 0.14];
b2(3).FaceColor=[0.12 0.56 0.34]; b2(4).FaceColor=[0.20 0.45 0.72];
ylabel(ax2,'全 22 s 静止误报总帧数 + 1 (对数轴)'); ylim(ax2,[0.8 1.2e6]);
title(ax2,'B. 三档连续斜坡 2..24 s 全程静止误报对比（4角含盲角 9.375°）','FontSize',11,'FontWeight','bold');
legend(ax2,mLbl,'Location','north','Orientation','horizontal','FontSize',8.5);
for g=1:4
    xt=b2(g).XEndPoints; yt=b2(g).YEndPoints;
    for ii=1:numel(xt)
        text(ax2,xt(ii),yt(ii)*1.25,sprintf('%d',badMat(ii,g)),'HorizontalAlignment','center','FontSize',7.8);
    end
end

% === Panel C: 共模热频漂 df0 (0 / +50 / +200 mHz) 耦合 +0.5 mHz/s 斜坡 ===
ax3=nexttile(tl,3); hold(ax3,'on'); grid(ax3,'on');
cd=sc.common_drift_pairs;
df0s=[0 50 200];
quad1D=zeros(1,3); quadBox=zeros(1,3); quadLin=zeros(1,3); quadOra=zeros(1,3);
badOra=zeros(1,3); badLin=zeros(1,3);
for k=1:3
    g1=cd([cd.df0_mHz]==df0s(k) & strcmp({cd.method},'iq_1D_box'));
    gb=cd([cd.df0_mHz]==df0s(k) & strcmp({cd.method},'fisher_2D_box'));
    gl=cd([cd.df0_mHz]==df0s(k) & strcmp({cd.method},'fisher_2D_lin'));
    go=cd([cd.df0_mHz]==df0s(k) & strcmp({cd.method},'oracle_2D'));
    quad1D(k)=100*mean([g1.quad_ok]);
    quadBox(k)=100*mean([gb.quad_ok]);
    quadLin(k)=100*mean([gl.quad_ok]);
    quadOra(k)=100*mean([go.quad_ok]);
    badOra(k)=sum([go.static_full10s_bad]);
    badLin(k)=sum([gl.static_full10s_bad]);
end
yyaxis(ax3,'left');
b3=bar(ax3,1:3,[quad1D' quadBox' quadLin' quadOra'],'grouped');
b3(1).FaceColor=[0.82 0.25 0.20]; b3(2).FaceColor=[0.88 0.58 0.14];
b3(3).FaceColor=[0.12 0.56 0.34]; b3(4).FaceColor=[0.20 0.45 0.72];
ylabel(ax3,'镜像四元组通过率 (%)'); ylim(ax3,[0 132]);
yyaxis(ax3,'right');
plot(ax3,1:3,badLin,'s-','Color',[0.05 0.42 0.20],'LineWidth',1.8,'MarkerFaceColor','w');
plot(ax3,1:3,badOra,'d--','Color',[0.16 0.36 0.65],'LineWidth',1.6,'MarkerFaceColor','w');
ylabel(ax3,'全 10 s 静止误报总帧数 (3角合计)'); ylim(ax3,[0 55000]);
set(ax3,'XTick',1:3,'XTickLabel',{'df0=0 mHz','df0=+50 mHz (~0.1°C)','df0=+200 mHz (~0.4°C)'},'FontSize',9.2);
title(ax3,'C. 无 PLL 共模热频漂 + 0.5 mHz/s 斜坡耦合压测（连真值上限同溃）','FontSize',10.6,'FontWeight','bold');
legend(ax3,{'1D箱式四元组','2D箱式四元组','2D线性四元组','真值上限四元组','2D线性静止误报','真值上限静止误报'}, ...
    'Location','north','NumColumns',3,'FontSize',7.6);

% === Panel D: 9.375° 归因 + 原生 Simulink + 单芯片统一 RTL 整机实测 ===
ax4=nexttile(tl,4); axis(ax4,'off');
syn=soc.full_chip_synthesis;
osyn=soc.obs_v3_standalone_synthesis;
sclk=soc.soc_closed_loop;
bd=sc.blind_dissection;
b9id=bd(abs([bd.angle]-9.375)<1e-3 & strcmp({bd.model},'ideal_cont_noiseless') & [bd.polarity]==0);
b9m7=bd(abs([bd.angle]-9.375)<1e-3 & strcmp({bd.model},'m7_fix_20uV') & [bd.polarity]==0);
lines={
    '【第75号 9.375° 归因、原生 Simulink 与单芯片统一 RTL 总览】'
    ''
    '1. 9.375° 残差拆解 (50 mHz 末秒静止均速, uRad/s):'
    sprintf('   · 理想连续无噪 : 2Dc(9项)=%+.2f | +3a(11项)=%+.2f', b9id.x2Dc_9.seg4_mean480_urad_s, b9id.x2Dc_3a_11.seg4_mean480_urad_s)
    sprintf('   · m7_fix 20uV  : 2Dc(9项)=%+.2f | +3a(11项)=%+.2f (m0差异+2.54)', b9m7.x2Dc_9.seg4_mean480_urad_s, b9m7.x2Dc_3a_11.seg4_mean480_urad_s)
    ''
    sprintf('2. 零脚本原生 Simulink (hrg_ramp75_native.slx, 5场景 %d 帧):', nat.total_frames)
    sprintf('   · 频差最大差 %.2e mHz | 就绪差 0 | 校正角最大差 %.2e rad', ...
        max([nat.cases.max_err_held_mHz]), max([nat.cases.max_err_ang_rad]))
    ''
    '3. hrg_obs_split_q24.v v3 双模式 xsim & 独立 Artix-7 综合:'
    sprintf('   · xsim: boxcar(%d帧) & linear(%d帧) 全 0 差 (182拍)', ...
        soc.obs_v3_dual_mode.boxcar_compat_74.frames, soc.obs_v3_dual_mode.linear_trend_75.frames)
    sprintf('   · 独立综合 xc7a100t: LUT=%d | FF=%d | BRAM=%d | DSP=%d | WNS=%+.2f ns', ...
        osyn.slice_luts, osyn.slice_registers, osyn.block_ram_tile, osyn.dsps, osyn.wns_ns)
    ''
    '4. 单芯片统一后端 hrg_five_wa_top.v 26状态实时闭环 + 整机综合体检:'
    sprintf('   · 实时机电闭环: %d 拍 (%d 帧), 驱动/Stokes/融合/校正角全 0 差', ...
        sclk.ticks, sclk.out_events)
    sprintf('   · 整机综合: LUT=%d (旧u_core占98.2%%) | FF=%d | BRAM=%d | WNS=%+.1f ns', ...
        syn.slice_luts, syn.slice_registers, syn.block_ram_tile, syn.wns_ns)
    '   · 重大发现: 旧核单拍64b组合逻辑超xc7a100t容量7x, 第76号须FSM串行化!'
};
text(ax4,0.02,0.97,strjoin(lines,newline),'Units','normalized','VerticalAlignment','top', ...
    'FontSize',8.8,'Interpreter','none','BackgroundColor',[0.96 0.98 1.0], ...
    'EdgeColor',[0.35 0.50 0.72],'Margin',8);
title(ax4,'D. 9.375° 残差拆解 & 原生 Simulink / 单芯片统一 RTL 验证总览','FontSize',11,'FontWeight','bold');

outPng=fullfile(folder,'timing75_scoreboard.png');
exportgraphics(fig,outPng,'Resolution',180);
close(fig);
fprintf('Saved %s\n',outPng);
end
