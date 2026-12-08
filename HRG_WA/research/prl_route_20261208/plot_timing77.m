function plot_timing77(folder)
% 第77号可视化。将内部跟踪、前馈抖动、方向判决和拒发分图，避免以单个指标代替整机结论。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(folder,'timing77_score.json')));
d=jsondecode(fileread(fullfile(folder,'timing77_diagnostic.json')));
f=figure('Visible','off','Color','w','Position',[25 25 1380 840]);g=onCleanup(@()close(f));
if isprop(f,'Theme'),f.Theme='light';end
set(f,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei','DefaultAxesFontSize',11);
l=tiledlayout(f,2,2,'TileSpacing','loose','Padding','loose');
title(l,'双向频漂与低速换向  |  二阶预测改善跟踪，方向通过数未提高','FontSize',18);
c=[.1 .36 .59;.83 .35 .10;.03 .5 .43];
d1=s.diagnostic;angles=string([d1(1:4).angle])+"°";
err=reshape(abs([d1.up_mean_mHz]-[d1.down_mean_mHz])/2,4,2);
noise=reshape([d1.flat_std_mHz],4,2)*1000;
for j=1:2
    ax=nexttile(l);
    if j==1
        v=err;ttl='上升与下降段的相位率误差半差绝对值';units='频率等效偏差（mHz）';
    else
        v=noise;ttl='最后 1.5 秒恒频段的相位率波动';units='频率等效标准差（μHz）';
    end
    b=bar(ax,v);grid(ax,'on');xticks(ax,1:4);xticklabels(ax,angles);
    for k=1:2,b(k).FaceColor=c(k,:);end
    ylabel(ax,units);title(ax,ttl);legend(ax,{'一阶基线','二阶预测'},'Location','southoutside','Orientation','horizontal','Box','off');
end
% 三个反例均取基线驱动第一段运动末秒。将不足门限的具体位置和事后对照列出。
ax=nexttile(l);methods={'matched','trend','oracle'};ang=[9.375 16.875 63.125];pol=[-1 1 -1];
v=zeros(3,3);
for j=1:3
    for k=1:3
        z=d(strcmp({d.dataset},'timing77_a1') & strcmp({d.source},methods{k}) & [d.angle]==ang(j) & [d.polarity]==pol(j));
        assert(isscalar(z));
        if ~isempty(z.fail),v(j,k)=z.fail(1).below_amp;end
    end
end
b=bar(ax,v);grid(ax,'on');ylim(ax,[0 1350]);xticks(ax,1:3);xticklabels(ax,{'9.375° 负','16.875° 正','63.125° 负'});
for k=1:3
    b(k).FaceColor=c(k,:);text(ax,b(k).XEndPoints,v(:,k)'+65,string(v(:,k)),'HorizontalAlignment','center');
end
title(ax,'事后对照  |  第一段运动末秒低于幅值门限的帧数');ylabel(ax,'帧数（共 1700 帧）');
legend(ax,{'原融合','参考时间对齐','准确频差诊断'},'Location','southoutside','Orientation','horizontal','Box','off');
ax=nexttile(l);r=s.records;v=zeros(4,3);src={'normal','gap','none'};
for j=1:4
    for k=1:3
        z=r(strcmp({r.arm},'prl64') & [r.angle]==d1(j).angle & strcmp({r.reference},src{k}));
        assert(numel(z)==3);v(j,k)=100*(1-sum([z.blocked])/(3*30*1700));
    end
end
b=bar(ax,v);grid(ax,'on');ylim(ax,[0 115]);xticks(ax,1:4);xticklabels(ax,angles);
for k=1:3,b(k).FaceColor=c(k,:);end
title(ax,'一阶基线  |  参考缺测影响集中在 9.375°');ylabel(ax,'第 2 秒后可用帧比例（%）');
text(ax,b(2).XEndPoints(1),v(1,2)+5,sprintf('%.1f',v(1,2)),'HorizontalAlignment','center');
text(ax,b(3).XEndPoints(1),4,'0','HorizontalAlignment','center');
legend(ax,{'正常参考','缺测 4 秒','无参考'},'Location','southoutside','Orientation','horizontal','Box','off');
exportgraphics(f,fullfile(folder,'timing77_scoreboard.png'),'Resolution',125);
end
