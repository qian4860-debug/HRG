function plot85c(folder)
% 从归档表重绘，不依赖工作区缓存。每个点对应一次工况，避免把各帧当成独立样本。
if nargin<1,folder=fileparts(mfilename('fullpath'));end
get=@(n)readtable(fullfile(folder,[n '.csv']));
P=get('pairs85c');Q=get('transfer85c');T=get('thermal86');U=get('bound86_holdout');
fig=figure('Visible','off','Color','white','Position',[30 30 1340 830]);
done=onCleanup(@()close(fig)); %#ok<NASGU>
set(fig,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei',...
    'DefaultAxesFontSize',11,'DefaultAxesColorOrder',[.05 .28 .53;.04 .55 .49;.83 .32 .12]);
tiledlayout(2,2,'TileSpacing','compact','Padding','loose');
nexttile;B=P(P.mode==3 & ~P.training,:);F=Q(Q.arm==2 & Q.speed>0,:);
assert(isequal(B.minus,F.id));bar([B.prior_pct B.joint_pct F.scale_pct]);grid on
xticklabels({'10 / 冷起','10 / 31°','10 / 19°','16 / 23°','32 / 38°','7 / 11°'});
xlabel('速率幅值 (µrad/s) / 初始条件');ylabel('差分标度误差 (%)');
title('分时复用  |  同一秒内的六对留出');legend('85B','联合标定','联合标定 + 细量化','Location','southoutside','Orientation','horizontal');
nexttile;L=Q(Q.arm==3,:);bar(reshape(L.scale_pct,3,[])');grid on;xticklabels({'10 / 19°','16 / 23°','7 / 11°'});
xlabel('速率幅值 (µrad/s) / 初始角');ylabel('差分标度误差 (%)');title('同轨延长  |  原量化、固定系数');
legend('(1, 2] s','(1, 6] s','(5, 6] s','Location','southoutside','Orientation','horizontal');
nexttile;hold on
for m=1:3
    I=T.mode==m;scatter(T.T_C(I),1000*T.maxErr_C(I),46,'filled');
end
grid on;ylabel('有效段最大测温误差 (m°C)');xlabel('起始温度 (°C)');title('双源内生测温  |  两档 Q，共 36 条载波轨');
legend('连续','分时非复用','分时复用','Location','southoutside','Orientation','horizontal');
nexttile;hold on
for j=1:3
    I=U.rep==j;scatter(find(I),U.maxU_mHz(I),24,'filled');
end
yline(.05,'--','0.05 mHz','HandleVisibility','off');grid on;xlim([0 145]);
ylabel('各轨有效包的最大 U (mHz)');xlabel('复用第 84C 号轨迹的回放序号');
title('独立相位旁证  |  仅统计已取得可信界的相邻包');
legend('2 µrad','3 µrad','4 µrad','Location','southoutside','Orientation','horizontal');
exportgraphics(fig,fullfile(folder,'comparison85c.png'),'Resolution',135);
end
