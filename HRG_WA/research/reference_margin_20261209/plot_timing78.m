function plot_timing78(folder)
% 第78号记分板。回放和新样本分开显示，拒发与运动漏判使用不同分母。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(folder,'timing78_score.json')));
q=jsondecode(fileread(fullfile(folder,'timing78_paired.json')));
p=jsondecode(fileread(fullfile(folder,'timing78_protocol.json')));
r=s.summary;tab=q.tables;methods={'base','age','oracle'};names={'固定权重','参考按时间降权','准确频差诊断'};
c=[.15 .36 .57;.01 .53 .45;.77 .39 .12];
f=figure('Visible','off','Color','w','Position',[20 20 1390 865]);g=onCleanup(@()close(f));
if isprop(f,'Theme'),f.Theme='light';end
set(f,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei','DefaultAxesFontSize',11);
l=tiledlayout(f,2,2,'TileSpacing','loose','Padding','loose');
title(l,'参考时间与低速方向判决  |  120 条新轨迹，保持原有判决门限','FontSize',18);
% 将跳变故障单独列出，避免正常条件的通过数掩盖错误方向。
fault=tab(strcmp({tab.group},'angle') & strcmp({tab.source},'jump') & strcmp({tab.method},'age'));
assert(numel(fault)==4);
[~,worst]=max([fault.reverse]);
subtitle(l,sprintf('单点相位跳变  |  %.3f° 出现 %d 帧静止误发、%d 帧反向输出', ...
    fault(worst).value,fault(worst).static_bad,fault(worst).reverse),'FontSize',12,'Color',[.65 .16 .08]);
v=zeros(5,3);a=zeros(4,2);gap=zeros(4,3);
for j=1:3
    for i=1:5
        x=r(strcmp({r.profile},p.profile{i}) & strcmp({r.source},'clean') & strcmp({r.method},methods{j}));
        assert(isscalar(x));v(i,j)=x.passed;
    end
end
for i=1:4
    rows=tab(strcmp({tab.group},'angle') & [tab.n]==30);
    byAngle=rows([rows.value]==p.angles_deg(i));
    for j=1:2
        x=byAngle(strcmp({byAngle.source},'clean') & strcmp({byAngle.method},methods{j}));
        a(i,j)=x.below;
    end
    for j=1:3
        src={'clean','gap','absent'};
        x=byAngle(strcmp({byAngle.source},src{j}) & strcmp({byAngle.method},'age'));
        gap(i,j)=100*(1-x.blocked/x.post_frames);
    end
end
ax=nexttile(l);b=bar(ax,v);grid(ax,'on');ylim(ax,[0 28]);yticks(ax,0:6:24);
for j=1:3
    b(j).FaceColor=c(j,:);text(ax,b(j).XEndPoints,v(:,j)'+1.2,string(v(:,j)),'HorizontalAlignment','center','FontSize',10);
end
xticks(ax,1:5);xticklabels(ax,{'固定','共模独变','频差独变','同向','反向'});
title(ax,'正常参考  |  五段末秒均合格的轨迹');ylabel(ax,'通过数（每组 24 条）');
legend(ax,names,'Location','southoutside','Orientation','horizontal','Box','off');
ax=nexttile(l);vv=zeros(2,3);
for i=1:2
    for j=1:3
        z=r(strcmp({r.profile},sprintf('replay%d',75+i)) & strcmp({r.method},methods{j}));
        vv(i,j)=z.passed;
    end
end
b=bar(ax,vv);grid(ax,'on');ylim(ax,[0 14]);yticks(ax,0:3:12);
for j=1:3
    b(j).FaceColor=c(j,:);text(ax,b(j).XEndPoints,vv(:,j)'+.6,string(vv(:,j)),'HorizontalAlignment','center');
end
xticks(ax,1:2);xticklabels(ax,{'76 号双动态','77 号双向频漂'});title(ax,'历史回放  |  两组通过数变化方向相反');ylabel(ax,'通过数（每组 12 条）');
legend(ax,names,'Location','southoutside','Orientation','horizontal','Box','off');
labels=string(p.angles_deg')+"°";
ax=nexttile(l);b=bar(ax,a);grid(ax,'on');xticks(ax,1:4);xticklabels(ax,labels);
for j=1:2
    b(j).FaceColor=c(j,:);text(ax,b(j).XEndPoints,a(:,j)'+max(1,max(a(:))*.05),string(a(:,j)),'HorizontalAlignment','center','FontSize',9);
end
ylim(ax,[0 max(2,max(a(:))*1.2)]);title(ax,'正常参考  |  运动末秒低于 480 ms 幅度门限');ylabel(ax,'帧数（每个初角共 68000 帧）');
legend(ax,names(1:2),'Location','southoutside','Orientation','horizontal','Box','off');
ax=nexttile(l);b=bar(ax,gap);grid(ax,'on');xticks(ax,1:4);xticklabels(ax,labels);
for j=1:3
    b(j).FaceColor=c(j,:);text(ax,b(j).XEndPoints,gap(:,j)'+5,string(round(gap(:,j),1)),'HorizontalAlignment','center','FontSize',9);
end
ylim(ax,[0 116]);yticks(ax,0:25:100);
title(ax,'参考按时间降权  |  第 2 秒后的可用率');ylabel(ax,'可用帧比例（%）');
legend(ax,{'完整','缺测 2 秒','无参考'},'Location','southoutside','Orientation','horizontal','Box','off');
exportgraphics(f,fullfile(folder,'timing78_scoreboard.png'),'Resolution',120);
end
