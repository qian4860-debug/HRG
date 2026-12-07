function plot_timing72(folder)
% 第72号闭环对照，恢复事件按完整轨迹计数。下图固定展示首个初角和首个种子，避免事后挑选。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(folder,'timing72_score.json')));
all=s.results;all=all([all.panel]==1);
arms={'m3','m7','m7_fix','m7_reverse','m7_fix_heat'};
names={'无残留','未补偿','已补偿','反号','补偿后 +5 mHz'};
f=figure('Visible','off','Color','w','Position',[20 20 1360 820]);g=onCleanup(@()close(f));
if isprop(f,'Theme'),f.Theme='light';end
set(f,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei','DefaultAxesFontSize',11);
l=tiledlayout(f,2,2,'TileSpacing','loose','Padding','loose');
title(l,'跨帧残留与回零  |  4 个初角 × 3 组种子，每条 12 s','FontSize',17);
c=[.33 .46 .54;.78 .3 .1;.03 .48 .46;.63 .32 .13;.34 .29 .60];
peak=zeros(5,1);passed=zeros(5,2);out=zeros(5,20400);
for i=1:5
    r=all(strcmp({all.arm},arms{i}));peak(i)=r.max_carrier_uV;
    passed(i,:)=[r.events([2 4]).transition];
    a=jsondecode(fileread(fullfile(folder,['timing72_p1_' arms{i} '.json'])));
    out(i,:)=double(a.rows(1).direction)-49;
end
ax=nexttile(l);b=barh(ax,peak,.6,'FaceColor','flat');b.CData=c;
set(ax,'YDir','reverse','YTick',1:5,'YTickLabel',names);grid(ax,'on');xlim(ax,[0 3.9]);
title(ax,'12 s 载波投影误差的轨迹最大值');xlabel(ax,'误差（μV）');
for i=1:5,text(ax,peak(i)+.05,i,sprintf('%.3f',peak(i)),'FontSize',11);end
ax=nexttile(l);b=barh(ax,passed);b(1).FaceColor=[.05 .35 .57];b(2).FaceColor=[.06 .59 .54];
set(ax,'YDir','reverse','YTick',1:5,'YTickLabel',names);grid(ax,'on');xlim(ax,[0 12]);xticks(ax,0:2:12);
legend(ax,{'第 1 次回零','第 2 次回零'},'Location','southeast','Box','off');
title(ax,'切换前状态成立且回零成功');xlabel(ax,'通过轨迹数（共 12 条）');
ax=nexttile(l,[1 2]);t=(0:20399)/1700;
truth=double(t>=2.5 & t<5)-double(t>=7.5 & t<10);
imagesc(ax,t,1:5,[truth;out([1 2 3 5],:)]);
colormap(ax,[.14 .35 .60;.91 .93 .94;.82 .31 .10]);clim(ax,[-1.5 1.5]);
set(ax,'YTick',1:5,'YTickLabel',[{'真值'} names([1 2 3 5])],'XTick',[0 2.5 5 7.5 10 12]);
hold(ax,'on');xline(ax,[2.5 5 7.5 10],'k:');yline(ax,1.5:4.5,'w','LineWidth',2);
title(ax,'25.3125°，第 1 组种子  |  蓝色为负向，浅灰为待确认或零输入，橙色为正向');
xlabel(ax,'仿真时间（s）');
exportgraphics(f,fullfile(folder,'timing72_scoreboard.png'),'Resolution',130);
end
