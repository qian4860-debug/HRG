function plot_timing73(folder)
% 从逐条记分板汇总。四个图分别回答静止、恢复、保真和能否给出估计。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(folder,'timing73_score.json')));
r=s.summary;methods={'new50','reference','iq','oracle'};freq=[45 50 55];
colors=[.49 .54 .60;.16 .36 .60;.01 .51 .45;.81 .36 .12];
st=zeros(3,4);re=zeros(3,2);gp=zeros(3,4);ev=gp;
for i=1:3
    for j=1:4
        a=r([r.panel]==1 & [r.split]==freq(i) & strcmp({r.method},methods{j}));
        st(i,j)=a.static.passed;
        if j==3,re(i,:)=[a.returns.recoveries];end
    end
    a=r([r.panel]==3 & [r.split]==freq(i) & strcmp({r.method},'iq'));
    p=a.pairs([a.pairs.segment]==3);assert(all([p.valid]));
    gp(i,:)=[p.gain];ev(i,:)=[p.even]*1000;
end
f=figure('Visible','off','Color','w','Position',[25 25 1370 840]);g=onCleanup(@()close(f));
if isprop(f,'Theme'),f.Theme='light';end
set(f,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei','DefaultAxesFontSize',11);
l=tiledlayout(f,2,2,'TileSpacing','loose','Padding','loose');
title(l,'频差阶跃后，低速增益保留，静止与回零仍有失败','FontSize',18);
ax=nexttile(l);b=bar(ax,st);grid(ax,'on');
for j=1:4
    b(j).FaceColor=colors(j,:);text(ax,b(j).XEndPoints,st(:,j)'+.55,string(st(:,j)),'HorizontalAlignment','center');
end
xticks(ax,1:3);xticklabels(ax,string(freq));ylim(ax,[0 14]);yticks(ax,0:3:12);
title(ax,'复现组  |  全程静止，末秒通过数（共 12 条）');xlabel(ax,'第 5 秒后的频差（mHz）');
legend(ax,{'固定 50 新表','合成参考','I/Q 自估','真值诊断'},'Location','southoutside','Orientation','horizontal','Box','off');
ax=nexttile(l);b=bar(ax,re,.72);grid(ax,'on');
for j=1:2
    b(j).FaceColor=colors(j+1,:);text(ax,b(j).XEndPoints,re(:,j)'+1,string(re(:,j)),'HorizontalAlignment','center');
end
xticks(ax,1:3);xticklabels(ax,string(freq));ylim(ax,[0 28]);yticks(ax,0:6:24);
title(ax,'复现组  |  I/Q 回零成功数（每次共 24 条）');xlabel(ax,'第 5 秒后的频差（mHz）');
legend(ax,{'第 5 秒回零','第 10 秒回零'},'Location','southoutside','Orientation','horizontal','Box','off');
% 同时显示镜像半差与半和。图内为留出组全部12对，禁止按成功与否筛选。
ax=nexttile(l);hold(ax,'on');grid(ax,'on');mk={'o','s','^'};
for i=1:3
    h(i)=scatter(ax,gp(i,:),ev(i,:),66,colors(i+1,:),mk{i},'filled'); %#ok<AGROW>
end
xline(ax,1,'k:');yline(ax,0,'k:');xlim(ax,[.985 1.015]);ylim(ax,[-4.5 4.5]);
xlabel(ax,'镜像增益（目标 0.9 到 1.1，横轴局部放大）');ylabel(ax,'镜像半和（μrad/s）');
title(ax,'留出组  |  I/Q 第二段运动，12 对增益均合格');
legend(ax,h,{'45 mHz','50 mHz','55 mHz'},'Location','southoutside','Orientation','horizontal','Box','off');
% 按实际轨迹统计阶跃后可用比例，缺测保留在分母中。
ax=nexttile(l);v=s.records;v=v([v.panel]==2);pct=zeros(2,2);
for i=1:2
    for j=1:2
        sel=[v.angle]==9.375+(i-1)*(68.4375-9.375) & strcmp({v.method},methods{j+1});
        assert(nnz(sel)==9);pct(i,j)=100*mean([v(sel).available]);
    end
end
b=bar(ax,pct);grid(ax,'on');
for j=1:2
    b(j).FaceColor=colors(j+1,:);text(ax,b(j).XEndPoints,pct(:,j)'+5,string(pct(:,j))+"%",'HorizontalAlignment','center');
end
xticks(ax,1:2);xticklabels(ax,{'9.375°','68.4375°'});ylim(ax,[0 118]);yticks(ax,0:25:100);
title(ax,'反例组  |  阶跃后可用帧占比（每角 9 条）');xlabel(ax,'驻波初角');ylabel(ax,'可用帧（%）');
legend(ax,{'合成参考','I/Q 自估'},'Location','southoutside','Orientation','horizontal','Box','off');
exportgraphics(f,fullfile(folder,'timing73_scoreboard.png'),'Resolution',120);
end
