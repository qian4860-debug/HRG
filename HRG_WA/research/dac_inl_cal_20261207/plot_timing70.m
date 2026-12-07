function plot_timing70(folder)
% 绘制第70号中文四联记分板（timing70_scoreboard.png）：
%   左上：四类DAC误差族（P1-P4）未校准 vs 独立标定 vs 错误标定 通过率（/72）与最大载波误差
%   右上：未见分段DAC（P4）独立标定前后在工作窗[-512,512]上的静态INL残差（含72%未见码）
%   左下：真定点（Q16/Q12/Q10）、非对称动态建立、关断泄漏与全叠加压力通过率与载波误差
%   右下：第69号第10/11组弱速反例 2(噪声) x 3(驱动) x 2(频差) 因子拆解同向命中率
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end

sc=jsondecode(fileread(fullfile(folder,'timing70_score.json')));
prot=jsondecode(fileread(fullfile(folder,'timing70_protocol.json')));
[profiles,cals]=dac70_build_profiles_and_cal(prot,2^-12);

% 构建臂名到统计结构的映射（同时合并Phase 1与Phase 2全部33臂）
armMap=containers.Map;
for i=1:numel(sc.arms)
    armMap(sc.arms(i).arm)=sc.arms(i);
end
if isfield(sc,'phase2_arms')
    for i=1:numel(sc.phase2_arms)
        armMap(sc.phase2_arms(i).arm)=sc.phase2_arms(i);
    end
end

fig=figure('Visible','off','Theme','light','Color','w','Position',[60 60 1600 1000]);
tl=tiledlayout(fig,2,2,'TileSpacing','compact','Padding','compact');
title(tl,'第70号：12位跨窗整形DAC非线性独立标定阈值、定点/动态解耦与反例拆解（33臂·2,376轨迹）', ...
    'FontName','Microsoft YaHei','FontSize',14,'FontWeight','bold');

% --- 子图1：P1/P4标定精度门槛曲线与错误标定对照 ---
ax1=nexttile(tl);
keys1={'ideal','P1_uncal','P1_wrong_sign','P1_cal_sparse','P1_cal_dmm_1p0uV','P1_cal_dmm_0p25uV', ...
       'P4_uncal','P4_wrong_stale','P4_cal_dense','P4_cal_dmm_1p0uV','P4_cal_dmm_0p25uV','P4_cal_dmm_0p05uV'};
lbl1={'理想基线','P1未校','P1反号错标','P1 6.25uV','P1 1.0uV','P1 0.25uV', ...
      'P4未校','P4过期错标','P4 6.25uV','P4 1.0uV','P4 0.25uV','P4 0.05uV'};
pass1=zeros(1,numel(keys1));
car1=zeros(1,numel(keys1));
for i=1:numel(keys1)
    a=armMap(keys1{i});
    pass1(i)=a.late.passed;
    car1(i)=a.late.max_carrier_uV;
end
yyaxis(ax1,'left');
b1=bar(ax1,pass1,'FaceColor','flat');
for i=1:numel(keys1)
    if contains(keys1{i},'uncal') || contains(keys1{i},'wrong')
        b1.CData(i,:)=[0.82 0.25 0.22];
    elseif strcmp(keys1{i},'ideal')
        b1.CData(i,:)=[0.28 0.45 0.72];
    elseif contains(keys1{i},'0p25') || contains(keys1{i},'0p05')
        b1.CData(i,:)=[0.18 0.62 0.38];
    else
        b1.CData(i,:)=[0.90 0.62 0.18];
    end
end
ylim(ax1,[0 78]);ylabel(ax1,'末秒通过轨迹数（满分72）','FontName','Microsoft YaHei');
yyaxis(ax1,'right');
semilogy(ax1,1:numel(keys1),car1,'ko-','LineWidth',1.6,'MarkerFaceColor','y');
ylabel(ax1,'最大6.8 kHz载波误差（uV，对数轴）','FontName','Microsoft YaHei');
xticks(ax1,1:numel(keys1));xticklabels(ax1,lbl1);xtickangle(ax1,28);
title(ax1,'A. 独立电压标定台架精度阈值曲线（P1稀疏75%未见码 / P4未见分段）','FontName','Microsoft YaHei','FontSize',11);
grid(ax1,'on');

% --- 子图2：P4未见分段DAC独立开环标定前后INL曲线（X轴） ---
ax2=nexttile(tl);
codes=(-2048:2047)';
win=(codes>=-256) & (codes<=256);
cW=codes(win);
tX=profiles.P4_unseen_segmented_1p0(win,1);
rSpX=tX-cals.P4_cal_sparse(win,1);
rDnX=tX-cals.P4_cal_dense(win,1);
plot(ax2,cW,tX,'Color',[0.82 0.25 0.22],'LineWidth',1.2,'DisplayName','P4真实INL(未校准, ~1 LSB)');
hold(ax2,'on');
plot(ax2,cW,rSpX,'Color',[0.16 0.55 0.82],'LineWidth',1.1,'DisplayName','6.25 uV分段稀疏残差(72%未见码)');
plot(ax2,cW,rDnX,'Color',[0.18 0.62 0.38],'LineWidth',1.1,'DisplayName','6.25 uV全码残差(仍留1.65 uV载波)');
hold(ax2,'off');
xlim(ax2,[-256 256]);
xlabel(ax2,'12位DAC有符号码（工作核心区[-256, 256]）','FontName','Microsoft YaHei');
ylabel(ax2,'X轴静态INL / 校准残差（LSB）','FontName','Microsoft YaHei');
title(ax2,'B. 未见非正弦分段DAC（P4）独立开环电压标定残差','FontName','Microsoft YaHei','FontSize',11);
legend(ax2,'Location','northwest','FontName','Microsoft YaHei');
grid(ax2,'on');

% --- 子图3：真定点悬崖(Q16/Q12/Q10/Q8)、动态建立/毛刺/泄漏解耦与同量程ADC ---
ax3=nexttile(tl);
keys3={'P4_cal_dmm_0p05uV','P4_0p05uV_fxp_Q16','P4_0p05uV_fxp_Q12','P4_0p05uV_fxp_Q10','P4_0p05uV_fxp_Q8', ...
       'P4_0p05uV_rc_only','P4_0p05uV_glitch_only','P4_0p05uV_leak_only','same_span_adc14_1p6','same_span_adc16_1p6'};
lbl3={'P4 0.05uV','+Q16定点','+Q12定点','+Q10定点','+Q8定点','仅RC建立','仅进位毛刺','仅关断泄漏','14b 1.6Vpp','16b 1.6Vpp'};
pass3=zeros(1,numel(keys3));
car3=zeros(1,numel(keys3));
for i=1:numel(keys3)
    a=armMap(keys3{i});
    pass3(i)=a.late.passed;
    car3(i)=a.late.max_carrier_uV;
end
yyaxis(ax3,'left');
b3=bar(ax3,pass3,'FaceColor',[0.25 0.55 0.75]);
ylim(ax3,[0 78]);ylabel(ax3,'末秒通过轨迹数（满分72）','FontName','Microsoft YaHei');
yyaxis(ax3,'right');
semilogy(ax3,1:numel(keys3),car3,'rs-','LineWidth',1.6,'MarkerFaceColor','w');
ylabel(ax3,'最大6.8 kHz载波误差（uV，对数轴）','FontName','Microsoft YaHei');
xticks(ax3,1:numel(keys3));xticklabels(ax3,lbl3);xtickangle(ax3,25);
title(ax3,'C. 定点截断、非对称建立、泄漏全叠加及同量程ADC对照','FontName','Microsoft YaHei','FontSize',11);
grid(ax3,'on');

% --- 子图4：第69号第10/11组反例2x3x2因子拆解 ---
ax4=nexttile(tl);
runs=sc.dissection.runs;
c10=runs(strcmp({runs.case},'G10_25p3125_neg'));
c11=runs(strcmp({runs.case},'G11_87p1875_pos'));
labels4=cell(1,numel(c10));
yMat=zeros(numel(c10),2);
for i=1:numel(c10)
    dm=c10(i).drive_mode;
    if strcmp(dm,'ef12_shift'),dm='EF12';elseif strcmp(dm,'static16'),dm='S16';else,dm='Ideal';end
    labels4{i}=sprintf('%.0fmHz/%guV/%s',1e3*c10(i).split_Hz,c10(i).noise_uV,dm);
    yMat(i,1)=c10(i).correct_pct;
    yMat(i,2)=c11(i).correct_pct;
end
bar(ax4,yMat);
hold(ax4,'on');
yline(ax4,88,'r--','LineWidth',1.5,'Label','88%通过线','FontName','Microsoft YaHei');
hold(ax4,'off');
ylim(ax4,[65 104]);
xticks(ax4,1:numel(c10));xticklabels(ax4,labels4);xtickangle(ax4,35);
ylabel(ax4,'末秒弱速同向命中率（%）','FontName','Microsoft YaHei');
title(ax4,'D. 第69号两条失败反例 2(频差)×2(噪声)×3(驱动) 因子拆解','FontName','Microsoft YaHei','FontSize',11);
legend(ax4,{'组10 (25.31°, -0.01)','组11 (87.19°, +0.01)'},'Location','southwest','FontName','Microsoft YaHei');
grid(ax4,'on');

outPng=fullfile(folder,'timing70_scoreboard.png');
exportgraphics(fig,outPng,'Resolution',180);
close(fig);
fprintf('Saved %s\n',outPng);
end
