function plot_timing65(folder)
% 从独立记分板出图，分别显示真实频差、观察时段、扰动配对效应及弱速与静止的取舍。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
b=jsondecode(fileread(fullfile(folder,'timing65_scoreboard.json')));r=b.angle_scan;
blue=[.03 .32 .57];orange=[.78 .31 .08];green=[.08 .50 .38];purple=[.45 .29 .59];ink=[.13 .17 .21];
f=figure('Visible','off','Color','white','Position',[60 60 1330 800]);guard=onCleanup(@()close(f)); %#ok<NASGU>
tl=tiledlayout(f,2,2,'TileSpacing','compact','Padding','compact');
ax=nexttile(tl);hold(ax,'on');colors=[blue;orange];styles={'--o','-s'};
for p=1:2
    for a=1:2
        names={'clean','both'};sel=r([r.split_Hz]==(p-1)*.05 & strcmp({r.arm},names{a}));
        rate=arrayfun(@(x)x.matched480_epochs(end),sel);
        plot(ax,[sel.beta_deg],rate,styles{a},'Color',colors(p,:),'MarkerSize',5,'LineWidth',1.25);
    end
end
yline(ax,0,':','HandleVisibility','off');xlabel(ax,'驻波初角 (°)');ylabel(ax,'480 ms 均值 (mrad/s)');
title(ax,'零输入，3–4 s，使用对应频差标定');legend(ax,{'零频差 · 无扰动','零频差 · 双扰动','50 mHz · 无扰动','50 mHz · 双扰动'},'Location','best','NumColumns',2);
ay=nexttile(tl);hold(ay,'on');aPair=[34.21875 55.78125];
for i=1:2
    for a=1:2
        sel=r([r.split_Hz]==.05 & [r.beta_deg]==aPair(i) & strcmp({r.arm},names{a}));
        plot(ay,1:4,sel.matched480_epochs,styles{a},'Color',colors(i,:),'MarkerSize',5,'LineWidth',1.25);
    end
end
xticks(ay,1:4);xticklabels(ay,{'0.48–1','1–2','2–3','3–4'});xlim(ay,[.8 4.2]);xlabel(ay,'观察时段 (s)');
yline(ay,0,':','HandleVisibility','off');ylabel(ay,'480 ms 均值 (mrad/s)');title(ay,'50 mHz 下的两个镜像初角');
legend(ay,{'34.22° · 无扰动','34.22° · 双扰动','55.78° · 无扰动','55.78° · 双扰动'},'Location','best','NumColumns',2);
az=nexttile(tl);q=b.disturbance_effects_mrad_s;splitKeys={matlab.lang.makeValidName('0'),matlab.lang.makeValidName('50')};
effects={'noise_minus_clean','dither_minus_clean','interaction','both_minus_clean'};h=zeros(4,2);
for j=1:2
    for i=1:4,h(i,j)=q.(splitKeys{j}).(effects{i}).rms_of_angle_means;end
end
bars=bar(az,h,'grouped','EdgeColor','none');bars(1).FaceColor=blue;bars(2).FaceColor=orange;
xticklabels(az,{'前端噪声','ADC 抖动','交互项','双扰动合计'});ylabel(az,'配对差的角度 RMS (mrad/s)');
title(az,'最后一秒，先按种子平均再对七角求 RMS');legend(az,bars,{'零频差','50 mHz'},'Location','best');
av=nexttile(tl);hold(av,'on');res=b.holdout.last_second.groups;cols=[1 5 2 6];
v=100*[res.zero.false_zero_fraction(cols)';res.positive.correct_fraction(cols)';res.negative.correct_fraction(cols)'];
bars=bar(av,1:3,v,'grouped','EdgeColor','none');c=[blue;green;orange;purple];
for j=1:4,bars(j).FaceColor=c(j,:);end
plot(av,[.58 1.42],[5 5],':','Color',ink,'HandleVisibility','off');ylim(av,[0 112]);yticks(av,0:20:100);
xticks(av,1:3);xticklabels(av,{'静止误宣向 ↓','+0.01 判对 ↑','−0.01 判对 ↑'});ylabel(av,'占全部评分帧 (%)');
title(av,'新初角与新种子，3–4 s，主预算 5%');legend(av,bars,{'原 240','查表 240','原 480','查表 480'},'Location','northwest','NumColumns',2);
title(tl,'五电极分时复用闭环的零速残余与弱速保留','Color',ink);
set([ax ay az av],'Color','white','YGrid','on','GridAlpha',.14,'XColor',ink,'YColor',ink,'FontName','Microsoft YaHei');
set(findall(f,'Type','text'),'Color',ink,'FontName','Microsoft YaHei');set(findall(f,'Type','legend'),'FontName','Microsoft YaHei','Color','white','TextColor',ink);
exportgraphics(f,fullfile(folder,'timing65_attribution.png'),'Resolution',145,'BackgroundColor','white');
end
