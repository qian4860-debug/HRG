function plot_timing62(folder)
% 画出同一条物理反转的两组原生观测，并以全部可评分帧为分母汇总主预算下的静止、弱速结果。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
b=jsondecode(fileread(fullfile(folder,'timing62_scoreboard.json')));
n=jsondecode(fileread(fullfile(folder,'timing62_native.json')));
i=find(strcmp({n.runs.family},'ramp300'));r=n.runs(i);dt=1/1700;
truth=.001*r.physical_urad_s(:);idx=find(truth<0,1);t=(r.t(:)-(idx-1)*dt)*1000;
blue=[.02 .32 .57];orange=[.73 .28 .04];ink=[.12 .15 .19];gray=[.66 .69 .73];
f=figure('Visible','off','Color','white','Position',[40 40 1220 870]);cl=onCleanup(@()close(f)); %#ok<NASGU>
tl=tiledlayout(f,3,1,'TileSpacing','compact','Padding','compact');
ax=nexttile(tl);hold(ax,'on');h(1)=stairs(ax,t,truth,'--','Color',ink,'LineWidth',1.45);
h(2)=plot(ax,t,r.rates(:,2),'Color',blue,'LineWidth',1.45);h(3)=plot(ax,t,r.rates(:,3),'Color',orange,'LineWidth',1.45);
xline(ax,0,':','Color',gray,'HandleVisibility','off');xlim(ax,[-120 560]);ylim(ax,[-.39 .39]);
ylabel(ax,'角速率 (mrad/s)');title(ax,'斜坡反转的单条原生闭环轨迹','Color',ink);
legend(ax,h,{'物理输入','240 ms 数值输出','480 ms 方向判据使用的估计'},'Orientation','horizontal','Location','southwest');
ay=nexttile(tl);hold(ay,'on');p=[r.direction(:,1),r.direction(:,2)];
k1=stairs(ay,t,p(:,1)+.065,'Color',blue,'LineWidth',1.25);k2=stairs(ay,t,p(:,2)-.065,'Color',orange,'LineWidth',1.25);
xline(ay,0,':','Color',gray,'HandleVisibility','off');xlim(ay,[-120 560]);ylim(ay,[-1.34 1.34]);
yticks(ay,[-1 0 1]);yticklabels(ay,{'负向','待确认','正向'});xlabel(ay,'相对物理转速首次变负的时间 (ms)');
title(ay,'5% 标定预算下的方向声明，两线略作纵向错开','Color',ink);
legend(ay,[k1 k2],{'240 ms 方向','480 ms 方向'},'Location','northeast','Orientation','horizontal');
az=nexttile(tl);hold(az,'on');groups={'zero_steady','step10_steady','step30_steady','step60_steady'};arms={'w240_p5','w480_p5'};
percent=zeros(4,2);
for j=1:4
    for w=1:2
        m=b.groups.(groups{j}).(arms{w});
        if j==1,percent(j,w)=100*m.false_direction_fraction;else,percent(j,w)=100*m.correct_confirmed_coverage;end
    end
end
bars=bar(az,1:4,percent,.68,'grouped','EdgeColor','none');bars(1).FaceColor=blue;bars(2).FaceColor=orange;
for w=1:2
    for j=1:4
        text(az,bars(w).XEndPoints(j),percent(j,w)+1.4,sprintf('%.1f',percent(j,w)), ...
            'Color',ink,'HorizontalAlignment','center','VerticalAlignment','bottom','FontSize',9);
    end
end
xlim(az,[.5 4.5]);ylim(az,[0 111]);yticks(az,0:20:100);xticks(az,1:4);
xticklabels(az,{'静止误宣向 ↓','±0.01 正确确认 ↑','±0.03 正确确认 ↑','±0.06 正确确认 ↑'});
ylabel(az,'占全部稳态帧 (%)');title(az,'留出集，转速单位 mrad/s','Color',ink);
legend(az,bars,{'240 ms 方向','480 ms 方向'},'Orientation','horizontal','Location','northwest');
title(tl,'固定 240 ms 数值输出，比较两个方向判断窗','Color',ink);
set([ax ay az],'Color','white','YGrid','on','GridAlpha',.14,'XColor',ink,'YColor',ink,'FontName','Microsoft YaHei');
set(findall(f,'Type','text'),'FontName','Microsoft YaHei');set(findall(f,'Type','legend'),'FontName','Microsoft YaHei','Color','white','TextColor',ink);
exportgraphics(f,fullfile(folder,'timing62_windows.png'),'Resolution',140,'BackgroundColor','white');
end
