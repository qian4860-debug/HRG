function plot_timing67(folder)
% 画两个后验静止误报段的机械相位、速率及对应正负输入发布数。数据取自独立 Python 记分板。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
j=jsondecode(fileread(fullfile(folder,'timing67_audit.json')));
f=figure('Visible','off','Color','white','Position',[20 30 1600 780]);guard=onCleanup(@()close(f)); %#ok<NASGU>
if isprop(f,'Theme'),f.Theme='light';end
set(f,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei');
layout=tiledlayout(f,2,3,'TileSpacing','loose','Padding','compact');
title(layout,'两处后验静止误报段　｜　固定 16 位 DAC 的反馈命令交叉回放','FontSize',17);
pal=[.18 .22 .27; .13 .43 .67; .79 .34 .12; .36 .58 .31];
labels={'16/16','14/16','16/14','14/14'};               % 依次表示幅度、正交分量的来源位宽
for beta=[57.421875 32.578125]
    trials=j.cases([j.cases.beta_deg]==beta);
    static=trials([trials.truth_mrad_s]==0);
    t=1000*((static.start_frame0:static.stop_frame0-1)-static.event_frame0)/j.frame_rate_Hz;
    ax=nexttile(layout);hold(ax,'on');
    for k=2:4
        plot(ax,t,static.plot_mechanical_delta_urad(:,k-1),'Color',pal(k,:),'LineWidth',1.4);
    end
    mark_episode(ax,t);
    ylabel(ax,'机械四倍角变化（μrad）');title(ax,sprintf('%.2f° 静止 · 相对 16/16',beta));
    legend(ax,labels(2:4),'Location','southoutside','Orientation','horizontal');
    ax=nexttile(layout);hold(ax,'on');
    for k=1:3
        plot(ax,t,static.plot_baseline_readout_rates_mrad_s(:,k),'Color',pal(k,:),'LineWidth',1.35);
    end
    for sign=[-1 1]
        yline(ax,sign*j.magnitude_threshold480_mrad_s,':','Color',[.32 .32 .32],'HandleVisibility','off');
    end
    mark_episode(ax,t);
    ylabel(ax,'频差补偿后速率（mrad/s）');title(ax,'16/16 同一补偿 · 虚线为幅度门限');
    legend(ax,{'机械角','干净 C/V','数字角'},'Location','southoutside','Orientation','horizontal');
    ax=nexttile(layout);
    speeds=[0 .01 -.01]; show=zeros(4,3,3);
    for col=1:3
        cs=trials([trials.truth_mrad_s]==speeds(col)).branches;
        for row=1:4
            show(row,col,:)=cs(row).event_negative_pending_positive;
        end
    end
    n=static.stop_frame0-static.event_frame0;
    imagesc(ax,(show(:,:,3)-show(:,:,1))/n,[-1 1]);
    % 暖色偏正向，蓝色偏负向；逐格再给出完整三态计数，能区分待确认和双向相抵。
    cmap=interp1([0 .5 1],[.59 .76 .89;1 1 1;.95 .71 .54],linspace(0,1,129));
    colormap(ax,cmap);set(ax,'XTick',1:3,'XTickLabel',{'静止','+0.01','−0.01'},'YTick',1:4,'YTickLabel',labels);
    for row=1:4
        for col=1:3
            text(ax,col,row,sprintf('%d / %d / %d',show(row,col,1),show(row,col,2),show(row,col,3)), ...
                'HorizontalAlignment','center','FontWeight','bold','FontSize',11,'Color',[.12 .16 .19]);
        end
    end
    title(ax,sprintf('后验目标段 %d 帧 · 负 / 待 / 正',n));
    ylabel(ax,'幅度来源 / 正交来源（位）');xlabel(ax,'真实输入（mrad/s）');
end
for ax=findall(f,'Type','axes')'
    set(ax,'Color','white','XColor',[.12 .15 .18],'YColor',[.12 .15 .18],'Box','off','FontSize',11);
end
set(findall(f,'Type','text'),'Color',[.12 .15 .18],'FontName','Microsoft YaHei');
set(findall(f,'Type','legend'),'Box','off','Color','white','TextColor',[.12 .15 .18],'FontName','Microsoft YaHei');
exportgraphics(f,fullfile(folder,'timing67_episode_replay.png'),'Resolution',135,'BackgroundColor','white');
end

function mark_episode(ax,t)
% 时间零点为静止误报段的首帧。相同的时间轴用于两个连续轨迹图。
xline(ax,0,'--','事件起点','HandleVisibility','off','Color',[.4 .4 .4]);
xlim(ax,[t(1) t(end)]);grid(ax,'on');ax.GridAlpha=.13;
xlabel(ax,'相对静止误报段起点的时间（ms）');
end
