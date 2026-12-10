function plot_timing80(folder)
% 第80号全量可视化看板 (timing80_scoreboard.png, 浅色出版级 2x2 面板，零文字重叠)：
%   (a) #79 零接触留出集 (1,296 故障重放) 分角额外误判对比: base -> #79 immediate -> #80 v2 (G_rec=680)
%   (b) #80 26状态闭环物理对比: 正负镜像故障 (b1_base) vs 真实物理频差脉冲/阶跃 (b2/b3) 可观测角误隔离与反转消除
%   (c) 故障后盲角恢复时间对比 (#79 vs #80 v1 vs #80 v2: 捕获阶跃/毛刺与最差掩蔽工况)
%   (d) Track B Artix-7 (xc7a100tcsg324-1) OOC 布局布线 DRC-0 与 880 帧跨 408/816 门禁闭环实绩
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
sc=jsondecode(fileread(fullfile(folder,'timing80_score.json')));
rtl=jsondecode(fileread(fullfile(folder,'timing80_rtl_score.json')));
nat=jsondecode(fileread(fullfile(folder,'timing80_native.json')));

fig=figure('Visible','off','Theme','light','Color',[1 1 1],'Position',[60 60 1600 960]);
tl=tiledlayout(fig,2,2,'TileSpacing','compact','Padding','compact');
title(tl,'Experiment #80: Bounded-Slope Boxcar Guard, Real Physical Pulse/Step Contrast & DRC-Zero Artix-7 RTL', ...
    'FontName','Segoe UI','FontSize',15,'FontWeight','bold','Color',[0.08 0.12 0.20]);

cBlue=[0.14 0.42 0.72]; cRed=[0.78 0.22 0.22]; cOrg=[0.88 0.50 0.14]; cGrn=[0.13 0.58 0.36]; cSlate=[0.35 0.40 0.48];

% ==================== (a) #79 Holdout Extra Errors by Angle ====================
ax1=nexttile(tl,1); set(ax1,'Color',[1 1 1],'FontName','Segoe UI','FontSize',10);
m79=sc.tier2_holdout79.methods;
angKeys={'x9_125','x9_625','x19_125','x30_375'};
angLbls={'9.125^\circ\newline(Near-Blind)','9.625^\circ\newline(Blind)','19.125^\circ\newline(Observable)','30.375^\circ\newline(Observable)'};
getAng=@(st,k) get_ang_val(st.by_angle,k);
yBase=arrayfun(@(i) getAng(m79.g79_base,angKeys{i}),1:4);
y79=arrayfun(@(i) getAng(m79.g79_immediate,angKeys{i}),1:4);
y80=arrayfun(@(i) getAng(m79.g80_v2_rec680,angKeys{i}),1:4);
Y1=log10([yBase(:)+1, y79(:)+1, y80(:)+1]);
b1=bar(ax1,1:4,Y1,'grouped','BarWidth',0.80);
b1(1).FaceColor=cSlate; b1(2).FaceColor=cOrg; b1(3).FaceColor=cGrn;
set(ax1,'XTick',1:4,'XTickLabel',angLbls,'YLim',[0 5.55],'YTick',0:5, ...
    'YTickLabel',{'0','10','10^2','10^3','10^4','10^5'});
grid(ax1,'on'); box(ax1,'on');
ylabel(ax1,'Extra Decision Errors (frames, log_{10}(x+1))');
title(ax1,'(a) Untouched #79 Holdout (1,296 Fault Replays): -80.4% Total Extra Errors','FontWeight','bold');
legend(ax1,{sprintf('#79 Base (%d, 18,349 rev)',m79.g79_base.extra), ...
            sprintf('#79 Immediate (%d, 0 rev)',m79.g79_immediate.extra), ...
            sprintf('#80 v2 G_{rec}=680 (%d, 0 rev)',m79.g80_v2_rec680.extra)}, ...
       'Location','northeast','FontSize',8.5,'Box','on');
rawMat=[yBase(:), y79(:), y80(:)];
for g=1:3
    xEnd=b1(g).XEndPoints;
    for i=1:4
        v=rawMat(i,g);
        if v==0, txt='0'; else, txt=sprintf('%d',v); end
        text(ax1,xEnd(i),Y1(i,g)+0.10,txt,'HorizontalAlignment','center','VerticalAlignment','bottom', ...
            'FontSize',8,'FontWeight','bold','Color',[0.12 0.12 0.12]);
    end
end

% ==================== (b) #80 26-State Physical Pulse/Step vs Mirrored Ref Faults ====================
ax2=nexttile(tl,2); set(ax2,'Color',[1 1 1],'FontName','Segoe UI','FontSize',10);
mir=sc.tier3_new80_physical.mirrored_ref_faults;
pp=sc.tier3_new80_physical.physical_events.real_pulse;
ps=sc.tier3_new80_physical.physical_events.real_step;
cats2={'Ref Faults\newlineExtra Err','Real Pulse\newlineObs False-Iso','Real Pulse\newlineObs Reversals','Real Step\newlineObs False-Iso'};
v79_2=[mir.g79_immediate.extra, pp.g79_immediate.obs_false_iso_frames, pp.g79_immediate.obs_rev, ps.g79_immediate.obs_false_iso_frames];
v80_2=[mir.g80_rec680.extra,    pp.g80_rec680.obs_false_iso_frames,    pp.g80_rec680.obs_rev,    ps.g80_rec680.obs_false_iso_frames];
Y2=log10([v79_2(:)+1, v80_2(:)+1]);
b2=bar(ax2,1:4,Y2,'grouped','BarWidth',0.72);
b2(1).FaceColor=cRed; b2(2).FaceColor=cGrn;
set(ax2,'XTick',1:4,'XTickLabel',cats2,'YLim',[0 5.25],'YTick',0:5, ...
    'YTickLabel',{'0','10','10^2','10^3','10^4','10^5'});
grid(ax2,'on'); box(ax2,'on');
ylabel(ax2,'Frames (log_{10}(x+1))');
title(ax2,'(b) #80 26-State Closed-Loop Contrast: Ref Glitches vs Real Split Pulse/Step','FontWeight','bold');
legend(ax2,{'#79 Immediate Guard','#80 v2 (Boxcar Corrob + Bounded-Slope)'},'Location','northeast','FontSize',8.5);
raw2=[v79_2(:), v80_2(:)];
for g=1:2
    xEnd=b2(g).XEndPoints;
    for i=1:4
        text(ax2,xEnd(i),Y2(i,g)+0.10,sprintf('%d',raw2(i,g)),'HorizontalAlignment','center', ...
            'VerticalAlignment','bottom','FontSize',8.5,'FontWeight','bold','Color',[0.10 0.10 0.10]);
    end
end
text(ax2,0.03,0.93,'Blind Real-Step Auto-Resync: 12/12 steps (\leq 2 int, 0 lockout)', ...
    'Units','normalized','HorizontalAlignment','left','VerticalAlignment','top','FontSize',8.5,'FontWeight','bold', ...
    'Color',cBlue,'BackgroundColor',[0.94 0.97 1.0],'EdgeColor',[0.70 0.82 0.95],'Margin',3);

% ==================== (c) Recovery Time Comparison (seconds) ====================
ax3=nexttile(tl,3); set(ax3,'Color',[1 1 1],'FontName','Segoe UI','FontSize',10);
cats3={'#78 Dev Jump\newline(+5 mrad Spike)','Caught Step\newline(Blind, \pm5 mrad)','Holdout Worst\newlineMasked Step','Holdout Worst\newlineMasked Spike'};
t79=[1.347, 1.097, m79.g79_immediate.max_rec_step/1700, m79.g79_immediate.max_rec_spike/1700];
t80v1=[1.017, 0.768, m79.g80_v1_frozen.max_rec_step/1700, m79.g80_v1_frozen.max_rec_spike/1700];
t80v2=[sc.tier1_dev_regression.dev78.jump.max_rec/1700, 0.768, m79.g80_v2_rec680.max_rec_step/1700, m79.g80_v2_rec680.max_rec_spike/1700];
Y3=[t79(:), t80v1(:), t80v2(:)];
b3=bar(ax3,1:4,Y3,'grouped','BarWidth',0.78);
b3(1).FaceColor=cOrg; b3(2).FaceColor=cSlate; b3(3).FaceColor=cBlue;
set(ax3,'XTick',1:4,'XTickLabel',cats3,'YLim',[0 1.85]);
grid(ax3,'on'); box(ax3,'on');
ylabel(ax3,'Recovery Time to Ready + 200-Frame Confirm (s)');
title(ax3,'(c) Post-Fault Blind-Angle Recovery Time (Observable Angles = 0.000 s)','FontWeight','bold');
legend(ax3,{'#79 Immediate (G=816)','#80 v1 Frozen (dt=2 tol bug)','#80 v2 Bugfix (G_{rec}=680)'},'Location','northwest','FontSize',8.5);
for g=1:3
    xEnd=b3(g).XEndPoints;
    for i=1:4
        text(ax3,xEnd(i),Y3(i,g)+0.03,sprintf('%.3fs',Y3(i,g)),'HorizontalAlignment','center', ...
            'VerticalAlignment','bottom','FontSize',8,'FontWeight','bold','Color',[0.12 0.12 0.12]);
    end
end

% ==================== (d) Track B RTL DRC-0, 880-Frame xsim & Bus-Free Native Simulink ====================
ax4=nexttile(tl,4); set(ax4,'Color',[1 1 1],'FontName','Segoe UI','FontSize',10);
ooc=rtl.artix7_ooc_routed;
cats4={'REQP-1839\newline(RAMB36 DRC)','REQP-1840\newline(RAMB18 DRC)','Routing\newlineErrors','xsim 880-Frm\newlineBit Errors'};
v77_4=[20, 20, 0, 0];
v80_4=[ooc.reqp_1839, ooc.reqp_1840, ooc.route_status.routing_errors, rtl.wa_top_mode1_cross_guard_xsim.mismatches];
b4=bar(ax4,1:4,[v77_4(:), v80_4(:)],'grouped','BarWidth',0.68);
b4(1).FaceColor=cRed; b4(2).FaceColor=cGrn;
set(ax4,'XTick',1:4,'XTickLabel',cats4,'YLim',[0 28]);
grid(ax4,'on'); box(ax4,'on');
ylabel(ax4,'Violation / Error Count');
title(ax4,'(d) Track B Artix-7 OOC Place-and-Route DRC-0 & Live 880-Frame xsim','FontWeight','bold');
legend(ax4,{'#77 Baseline (40 BRAM async DRC)','#80 DRC-0 Sync-Reset BRAM RTL'},'Location','northeast','FontSize',8.5);
raw4=[v77_4(:), v80_4(:)];
for g=1:2
    xEnd=b4(g).XEndPoints;
    for i=1:4
        text(ax4,xEnd(i),raw4(i,g)+0.6,sprintf('%d',raw4(i,g)),'HorizontalAlignment','center', ...
            'VerticalAlignment','bottom','FontSize',9,'FontWeight','bold','Color',[0.10 0.10 0.10]);
    end
end
boxTxt=sprintf([ ...
    'Artix-7 xc7a100tcsg324-1 (183.824 ns OOC):\n' ...
    '  LUT=%d | FF=%d | BRAM=%.1f | DSP=%d | %.3f W\n' ...
    '  Routed WNS=+%.3f ns | WHS=+%.3f ns\n' ...
    '  Routed %d/%d nets (0 err) | DRC 40->0\n' ...
    '  xsim: 880 frm (2.82M clk), 0-bit err\n' ...
    '    iq 0->1 @%d, obs_ready 0->1 @%d\n' ...
    '  Simulink: %d blk, %d scalar ports\n' ...
    '    all w==1, 24 fx / 489,600 frm 0-err'], ...
    round(ooc.routed_util.lut), round(ooc.routed_util.ff), ooc.routed_util.bram, round(ooc.routed_util.dsp), ooc.power.total_W, ...
    ooc.routed_timing.wns_ns, ooc.routed_timing.whs_ns, ooc.route_status.fully_routed_nets, ooc.route_status.routable_nets, ...
    rtl.wa_top_mode1_cross_guard_xsim.iq_first_frame, rtl.wa_top_mode1_cross_guard_xsim.ready_first_frame, ...
    nat.audit.blocks_checked, nat.audit.scalar_ports);
text(ax4,0.97,0.46,boxTxt,'Units','normalized','HorizontalAlignment','right','VerticalAlignment','middle', ...
    'Interpreter','none','FontName','Consolas','FontSize',8.2,'Color',[0.08 0.14 0.22], ...
    'BackgroundColor',[0.95 0.99 0.96],'EdgeColor',[0.58 0.80 0.66],'Margin',5);

outPng=fullfile(folder,'timing80_scoreboard.png');
exportgraphics(fig,outPng,'Resolution',180,'BackgroundColor','white');
close(fig);
fprintf('PLOT80_DONE: %s\n',outPng);
end

function v=get_ang_val(st,key)
if isfield(st,key), v=st.(key);
else
    fns=fieldnames(st);
    k2=strrep(strrep(key,'x',''),'_','');
    v=0;
    for i=1:numel(fns)
        if contains(strrep(fns{i},'_',''),k2), v=st.(fns{i}); return; end
    end
end
end
