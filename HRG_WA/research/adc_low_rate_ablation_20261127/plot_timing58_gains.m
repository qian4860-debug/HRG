function plot_timing58_gains(folder)
% 从独立正负输入的实测速率计算成对增益。各面板共用纵轴，展示同一轨迹换窗的差别。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
raw=jsondecode(fileread(fullfile(folder,'timing58_sweep.json'))); rows=raw.rows(:)';
arms=["clean","noise","dither","both"]; names={'无注入','仅噪声','仅抖动','同时注入'};
colors=[.05 .31 .50;.76 .29 .12;.34 .48 .28]; marks={'o','d','s'};
gain=nan(2,3,4,3);
for off=1:2
    for arm=1:4
        for group=1:3
            ix=arrayfun(@(r)r.offset_16(2)==8*(off-1) && r.seed_group==group && string(r.arm)==arms(arm),rows);
            sub=rows(ix); assert(numel(sub)==3);
            pos=sub([sub.truth_mrad_s]==.3); neg=sub([sub.truth_mrad_s]==-.3);
            gain(off,:,arm,group)=reshape((pos.rate_mrad_s(2:4)-neg.rate_mrad_s(2:4))/.6,1,3);
        end
    end
end
low=floor(20*min([.94;gain(:)]))/20; high=ceil(20*max([1.06;gain(:)]))/20;
f=figure('Visible','off','Color','white','Position',[100 80 1150 635]);
closeFigure=onCleanup(@()close(f)); %#ok<NASGU>
t=tiledlayout(f,2,3,'TileSpacing','compact','Padding','compact');
windows=round(raw.windows_s(2:4,:)*1000);
for off=1:2
    for w=1:3
        ax=nexttile(t); hold(ax,'on');
        fill(ax,[.65 4.35 4.35 .65],[.95 .95 1.05 1.05],[.86 .94 .89],'EdgeColor','none','HandleVisibility','off');
        yline(ax,1,':','HandleVisibility','off'); h=gobjects(3,1);
        for group=1:3
            h(group)=plot(ax,(1:4)+.075*(group-2),reshape(gain(off,w,:,group),1,4),marks{group}, ...
                'MarkerFaceColor',colors(group,:),'MarkerEdgeColor',colors(group,:),'MarkerSize',6);
        end
        set(ax,'Color','white','XColor',[.1 .1 .1],'YColor',[.1 .1 .1], ...
            'XTick',1:4,'XTickLabel',names,'YLim',[low high],'XLim',[.65 4.35],'YGrid','on');
        offsetName={'同步','Y 晚采 91.91 ns'};
        title(ax,sprintf('%s · %d–%d ms',offsetName{off},windows(w,1),windows(w,2)),'Color','black');
        if w==1, ylabel(ax,'成对增益'); end
        if off==1 && w==1, legend(ax,h,{'原失败组','新种子 A','新种子 B'},'Location','best','FontSize',8,'TextColor','black','Color','white'); end
    end
end
title(t,'16 位 / 8 倍 · 初角 39.375° · ±0.3 mrad/s · 阴影为 ±5% 增益门限','Color','black');
exportgraphics(f,fullfile(folder,'timing58_gains.png'),'Resolution',145);
end
