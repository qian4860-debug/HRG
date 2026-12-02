function plot_timing66(folder)
% 从独立计算的检查结果作图。前两图取第一组静止工况，后两图包含完整的六组配对。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
audit=jsondecode(fileread(fullfile(folder,'timing66_audit.json')));
p=audit.pairs;first=p(1).first_drive;assert(p(1).speed_mrad_s==0);
c14=[.03 .36 .67];c16=[.82 .34 .11];dark=[.12 .16 .20];
fig=figure('Visible','off','Color','w','Position',[80 80 1420 860]);
if isprop(fig,'Theme'),fig.Theme='light';end
guard=onCleanup(@()close(fig));set(fig,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei');
tiles=tiledlayout(fig,2,2,'TileSpacing','loose','Padding','compact');
title(tiles,'DAC 实际驱动电压与末秒速率、方向声明','FontSize',18,'FontWeight','bold','Color',dark);

% 保留 14/16 位相同输入；电压误差视图可在同一量纲上读出第一拍分歧。
ax=nexttile(tiles);hold(ax,'on');x=first.plot_slots;axisName=['X','Y'];
e=(first.plot_volts_V-first.plot_commands_V)*1e6;
plot(ax,x,e(1,:),'-o','MarkerSize',3,'Color',c14,'LineWidth',1.4);
plot(ax,x,e(2,:),'-s','MarkerSize',3,'Color',c16,'LineWidth',1.4);
yline(ax,0,'-','Color',[.7 .7 .7],'HandleVisibility','off');
xlabel(ax,'驱动窗内物理时隙（从 0 计）');ylabel(ax,'实际电压 − 命令（μV）');
title(ax,sprintf('%.3f° 静止，第 %d 帧%s轴首次驱动分歧',p(1).beta_deg,first.frame0+1,axisName(first.plot_axis0+1)));
legend(ax,{'14 位','16 位'},'Location','southoutside','Orientation','horizontal');

% 全轴、全驱动拍计算非重叠 50 帧 RMS；直接与反馈项按原样显示，未将 RMS 直接相加。
ax=nexttile(tiles);hold(ax,'on');r=p(1).rms_display_V;t=((1:numel(r.direct))-.5)*50/audit.frame_rate_hz;
plot(ax,t,1e6*r.direct,'Color',c14,'LineWidth',1.4);plot(ax,t,1e6*r.feedback,'Color',c16,'LineWidth',1.4);
xlim(ax,[0 4]);ylim(ax,[0 22]);ylabel(ax,'两轴驱动 RMS（μV）');xlabel(ax,'时间（s），每点汇总 50 帧');
title(ax,sprintf('%.3f° 静止，两条实际驱动轨迹的差异来源',p(1).beta_deg));
legend(ax,{'相同命令改变量化步长','闭环改变命令'},'Location','southoutside','Orientation','horizontal');

% 每组 3–4 s 原始 1700 帧，不对六条曲线、相反方向或角度取平均。
truth=[p.speed_mrad_s];mu=zeros(6,2);coverage=mu;labels=strings(1,6);
for i=1:numel(p)
    if p(i).speed_mrad_s==0,labels(i)=sprintf('%.2f°/0',p(i).beta_deg);
    else,labels(i)=sprintf('%.2f°/%+.2f',p(i).beta_deg,p(i).speed_mrad_s);end
    for j=1:2
        s=p(i).tail_scores(j);mu(i,j)=s.late_rate_mrad_s(2);
        coverage(i,j)=100*(s.late_positive480+s.late_negative480)/audit.tail_frames;
    end
end
ax=nexttile(tiles);hold(ax,'on');i=1:6;
plot(ax,i,truth,'x','Color',dark,'MarkerSize',10,'LineWidth',2);
plot(ax,i-.12,mu(:,1),'o','Color',c14,'MarkerFaceColor',c14,'MarkerSize',7);
plot(ax,i+.12,mu(:,2),'s','Color',c16,'MarkerFaceColor',c16,'MarkerSize',7);
decorate(ax,labels);ylabel(ax,'速率（mrad/s）');title(ax,'末秒 240 ms 速率输出均值');
legend(ax,{'输入真值','14 位','16 位'},'Location','southoutside','Orientation','horizontal');

ax=nexttile(tiles);h=bar(ax,i,coverage,.78);h(1).FaceColor=c14;h(2).FaceColor=c16;
decorate(ax,labels);ylabel(ax,'声明帧 / 1700 帧（%）');ylim(ax,[0 100]);
title(ax,{'末秒 480 ms 方向声明占比','静止时为误报，四组有输入时声明均同真值'});
legend(ax,{'14 位','16 位'},'Location','southoutside','Orientation','horizontal');
for ax=findall(fig,'Type','axes')'
    grid(ax,'on');set(ax,'Color','white','XColor',dark,'YColor',dark,'GridColor',dark,'GridAlpha',.12,'Box','off','FontSize',11);
end
set(findall(fig,'Type','text'),'Color',dark,'FontName','Microsoft YaHei');
set(findall(fig,'Type','legend'),'Color','white','TextColor',dark,'Box','off','FontName','Microsoft YaHei');
exportgraphics(fig,fullfile(folder,'timing66_drive_trace.png'),'Resolution',135,'BackgroundColor','white');
end

function decorate(ax,labels)
% 两个镜像角各占三个横坐标，标签报告初角与真实速率原始值。
set(ax,'XTick',1:6,'XTickLabel',labels,'XTickLabelRotation',0);xlim(ax,[.45 6.55]);
xline(ax,3.5,':','Color',[.5 .5 .5],'HandleVisibility','off');xlabel(ax,'驻波初角（°） / 输入速率（mrad/s）');
end
