function plot_timing69(folder)
% 逐工况最差值看板。百分数分母包含所有待确认帧，整轨失效单列，避免把拒发当成零误报。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
sets=cell(1,12);
for group=1:12
    data=jsondecode(fileread(fullfile(folder,sprintf('timing69_group%d.json',group))));
    sets{group}=data.rows(:);
end
train=vertcat(sets{1:3});held=vertcat(sets{4:6});extra=vertcat(sets{10:12});
extra=extra([extra.noise_uV]==20);
f=figure('Visible','off','Color','w','Position',[10 10 1500 885]);
guard=onCleanup(@()close(f)); %#ok<NASGU>
if isprop(f,'Theme'),f.Theme='light';end
set(f,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei','DefaultAxesFontSize',11);
layout=tiledlayout(f,2,2,'TileSpacing','loose','Padding','loose');
title(layout,'五电极分时闭环　｜　末秒方向判决，每条轨迹 1,700 帧','FontSize',18);
palette=[.04 .36 .57;.76 .28 .07];noise=0:20:80;bits=[16 12];
labels={'16 位静态','12 位整形','16 位静态 + 抖动','12 位整形 + 抖动'};
for metric=1:2
    ax=nexttile(layout);hold(ax,'on');lines=gobjects(4,1);
    for k=1:4
        j=1+mod(k-1,2);d=.5*(k>2);y=zeros(size(noise));
        for i=1:numel(noise)
            r=train([train.dac]==bits(j) & [train.dither]==d & [train.noise_uV]==noise(i));
            pair=worst(r);y(i)=pair(metric);
        end
        styles={'-o','-s','--o','--s'};
        lines(k)=plot(ax,noise,y,styles{k},'Color',palette(j,:),'LineWidth',1.7,'MarkerSize',6);
    end
    grid(ax,'on');xticks(ax,noise);xlim(ax,[-2 82]);xlabel(ax,'ADC 脚噪声（μV RMS）');
    if metric==1
        title(ax,'选参集  ·  最差静止误报率');ylim(ax,[-.3 10]);ylabel(ax,'误报（%）');
        yline(ax,1.5,':','1.5%','LabelHorizontalAlignment','left');
        legend(ax,lines,labels,'Location','northwest','Box','off');
    else
        title(ax,'选参集  ·  正负弱速中最低同向率');ylim(ax,[55 102]);ylabel(ax,'同向（%）');
        yline(ax,88,':','88%','LabelHorizontalAlignment','left');
    end
end
% 不同角度面板独立展示，避免将两批不同种子的差值解释成配对降噪效果。
ax=nexttile(layout);angles=unique([held.beta]);values=zeros(numel(angles),2);
for i=1:numel(angles)
    for j=1:2
        r=held([held.dac]==bits(j) & [held.beta]==angles(i));pair=worst(r);values(i,j)=pair(2);
    end
end
bars=bar(ax,values);bars(1).FaceColor=palette(1,:);bars(2).FaceColor=palette(2,:);
ylim(ax,[70 104]);yline(ax,88,'k:','88%');grid(ax,'on');xticks(ax,1:numel(angles));
xticklabels(ax,compose('%.3f',angles));ylabel(ax,'同向（%）');xlabel(ax,'驻波初角（°）');
title(ax,'40 μV 留出集  ·  各角最低同向率');legend(ax,bars,labels(1:2),'Location','northoutside','Orientation','horizontal','Box','off');
ax=nexttile(layout);axis(ax,[0 1 0 1]);axis(ax,'off');hold(ax,'on');
title(ax,'20 μV 独立复核  ·  每项 72 条轨迹');
cfg=jsondecode(fileread(fullfile(folder,'timing69_followup.json')));
names={'16 位静态 / ADC16','12 位整形 / ADC16','12 位整形 / ADC14  1.6 Vpp','12 位整形 / ADC14  1 Vpp × 0.8','12 位整形 / INL 0.25 LSB'};
header={'驱动与检测组合','静止最差','弱速最低','通过'};
x=[.0 .55 .73 .9];align={'left','center','center','center'};
for j=1:4
    text(ax,x(j),.88,header{j},'HorizontalAlignment',align{j},'FontWeight','bold','FontSize',12);
end
for i=1:5
    a=cfg.settings_dac_adc_span_gain_inl(i,:);
    r=extra([extra.dac]==a(1) & [extra.adc]==a(2) & [extra.span]==a(3) & [extra.gain]==a(4) & [extra.inl]==a(5));
    assert(numel(r)==72);ok=nnz([r.pass]);y=.88-.15*i;
    % 越轨或失锁仍计入分母，整组最差率不可计算，明确显示失效条数。
    bad=nnz(arrayfun(@(z)z.valid_frames~=6800 || any(z.clips),r));
    if bad
        fields={names{i},sprintf('%d 条失效',bad),'—',sprintf('%d/72',ok)};
    else
        v=worst(r);
        fields={names{i},sprintf('%.2f%%',v(1)),sprintf('%.2f%%',v(2)),sprintf('%d/72',ok)};
    end
    plot(ax,[0 1],[y+.07 y+.07],'-','Color',[.84 .87 .90]);
    for j=1:4
        col=[.09 .16 .22];if j==4,col=palette(1+(ok<72),:);end
        text(ax,x(j),y,fields{j},'HorizontalAlignment',align{j},'Color',col,'FontSize',11);
    end
end
exportgraphics(f,fullfile(folder,'timing69_scoreboard.png'),'Resolution',135);
end

function v=worst(r)
% 每项分别按静止最大值和弱速最小值取最差工况。判决三列为负向、待确认、正向。
assert(all([r.valid_frames]==6800) && ~any(vertcat(r.clips),'all'));
zero=r([r.truth]==0);weak=r([r.truth]~=0);
fp=arrayfun(@(x)sum(x.counts(1,[1 3])),zero);
hit=arrayfun(@(x)x.counts(1,2+sign(x.truth)),weak);
v=100*[max(fp) min(hit)]/1700;
end
