function plot_timing79(folder)
% 从配对评分表直接生成中文记分板。故障重复使用物理轨迹，报告帧数和实际条件数。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(folder,'timing79_summary.json')));
rows=s.tables;
if isstruct(rows),rows=num2cell(rows);end
methods={'base','immediate','confirm'};levels={'level_0.6','level_1.2','level_5'};
names={'固定权重','首段隔离','反号确认'};
colors=[.75 .28 .08;.02 .48 .37;.20 .33 .72];
v=zeros(3);rev=zeros(1,3);right=rev;off=rev;
for j=1:3
    for i=1:3
        r=pick(rows,methods{j},levels{i});v(i,j)=r.extra;
    end
    r=pick(rows,methods{j},'faults');rev(j)=r.reverse;
    right(j)=100*r.correct/r.moving;off(j)=100*r.moving_blocked/r.moving;
end
f=figure('Visible','off','Color','w','Position',[20 20 1280 820]);g=onCleanup(@()close(f));
if isprop(f,'Theme'),f.Theme='light';end
set(f,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei','DefaultAxesFontSize',11)
l=tiledlayout(f,2,2,'Padding','loose','TileSpacing','loose');
title(l,'参考异常保护  |  48 条留出轨迹 × 24 种相位故障','FontSize',17)
subtitle(l,'清洁参考下三种策略的方向和有效状态逐帧一致。两种保护均未通过全部故障验收。','FontSize',12)
ax=nexttile(l);b=bar(ax,v);grid(ax,'on')
for j=1:3
    b(j).FaceColor=colors(j,:);
    text(ax,b(j).XEndPoints,v(:,j)'+3400,string(v(:,j)),'HorizontalAlignment','center','FontSize',10)
end
xticks(ax,1:3);xticklabels(ax,{'0.6 mrad','1.2 mrad','5 mrad'});ylim(ax,[0 73500])
title(ax,'相对同一无故障轨迹新增的错误帧');ylabel(ax,'静止误发与运动反向（帧）')
legend(ax,names,'Location','southoutside','Orientation','horizontal','Box','off')
singleplot(nexttile(l),rev,colors,names,'运动中报反方向','帧数',22000,'%.0f')
singleplot(nexttile(l),right,colors,names,'全部运动帧的同向输出比例','比例 (%)',90,'%.2f')
singleplot(nexttile(l),off,colors,names,'全部运动帧中观测不可用的比例','比例 (%)',7,'%.2f')
exportgraphics(f,fullfile(folder,'timing79_scoreboard.png'),'Resolution',115)
end

function a=pick(rows,mode,tag)
% 分母统一采用留出组。历史回归与开发组不混入图内。
idx=cellfun(@(r)strcmp(r.group,'new') && strcmp(r.tag,tag) && strcmp(r.mode,mode),rows);
assert(nnz(idx)==1);a=rows{idx};
end

function singleplot(ax,v,c,labels,name,unit,top,fmt)
% 三个算法固定使用同一颜色顺序。
b=bar(ax,v,.58,'FaceColor','flat');b.CData=c;grid(ax,'on')
xticks(ax,1:3);xticklabels(ax,labels);ylim(ax,[0 top]);title(ax,name);ylabel(ax,unit)
text(ax,1:3,v+.05*top,compose(fmt,v),'HorizontalAlignment','center')
end
