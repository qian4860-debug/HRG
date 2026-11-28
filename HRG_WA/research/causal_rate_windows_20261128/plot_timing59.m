function plot_timing59(folder)
% 同一运行同时查看全程与反转细节，圆点标出该次运行实际第一次判对新方向的发布帧。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
data=jsondecode(fileread(fullfile(folder,'timing59_sweep.json')));
id=arrayfun(@(r)r.rep==1 && r.polarity==1 && r.beta_deg==39.375 && isequal(r.offset_16(:)',[0 8]),data.rows);
assert(nnz(id)==1); r=data.rows(id); t=data.time_s(:); v=r.rate_mrad_s;
edge=data.event_times_s(:)'; amplitude=data.input_amplitude_mrad_s;
truthT=[0 edge data.duration_s]; truth=[0 amplitude -amplitude 0 0];
blue=[0 .31 .55];orange=[.77 .31 .05];ink=[.12 .15 .19];green=[.87 .94 .89];
f=figure('Visible','off','Color','white','Position',[100 80 1080 730]);guard=onCleanup(@()close(f)); %#ok<NASGU>
tl=tiledlayout(f,2,1,'TileSpacing','compact','Padding','compact');ax=nexttile(tl);hold(ax,'on');
h(1)=stairs(ax,truthT,truth,'--','Color',ink,'LineWidth',1.5);
h(2)=plot(ax,t,v(:,1),'Color',blue,'LineWidth',1.35);h(3)=plot(ax,t,v(:,2),'Color',orange,'LineWidth',1.7);
for e=edge,xline(ax,e,':','Color',[.52 .54 .56],'HandleVisibility','off');end
xlim(ax,[0 data.duration_s]);ylim(ax,[-.62 .62]);grid(ax,'on');
title(ax,'完整闭环轨迹','Color',ink);xlabel(ax,'物理时间 (s)');ylabel(ax,'角速率 (mrad/s)');
legend(ax,h,{'施加转速','80 ms 窗','240 ms 窗'},'Orientation','horizontal','Location','southwest');
ax2=nexttile(tl);hold(ax2,'on');local=1000*(t-edge(2));span=[-35 235];
lo=-amplitude-data.absolute_limit_mrad_s;hi=-amplitude+data.absolute_limit_mrad_s;
fill(ax2,[0 span(2) span(2) 0],[lo lo hi hi],green,'EdgeColor','none','HandleVisibility','off');
stairs(ax2,[-35 0 span(2)],[amplitude -amplitude -amplitude],'--','Color',ink,'LineWidth',1.5);
plot(ax2,local,v(:,1),'Color',blue,'LineWidth',1.5);plot(ax2,local,v(:,2),'Color',orange,'LineWidth',1.8);
yline(ax2,0,':','Color',ink,'HandleVisibility','off');
colors=[blue;orange];
for j=1:2
    ix=find(local>=0 & local<480 & v(:,j)<0,1);
    plot(ax2,local(ix),v(ix,j),'o','MarkerSize',7,'MarkerFaceColor',colors(j,:),'MarkerEdgeColor','white');
    text(ax2,local(ix)+3,.035,sprintf('%.1f ms',local(ix)),'Color',colors(j,:),'FontWeight','bold');
end
text(ax2,6,lo+.025,'反转后的允许误差带','Color',[.12 .37 .23]);
xlim(ax2,span);ylim(ax2,[-.60 .44]);grid(ax2,'on');
title(ax2,'正转切换至反转，圆点为首次发布负角速率','Color',ink);xlabel(ax2,'相对反转时刻 (ms)');ylabel(ax2,'角速率 (mrad/s)');
title(tl,'五电极分时复用  |  初角 39.375°，Y 晚采半拍，第 1 组正向起步','Color',ink);
set([ax ax2],'Color','white','XColor',ink,'YColor',ink,'GridAlpha',.15,'FontName','Microsoft YaHei');
set(findall(f,'Type','text'),'FontName','Microsoft YaHei');set(findall(f,'Type','legend'),'Color','white','TextColor',ink,'FontName','Microsoft YaHei');
exportgraphics(f,fullfile(folder,'timing59_dynamic.png'),'Resolution',145,'BackgroundColor','white');
end
