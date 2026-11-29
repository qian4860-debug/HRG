function plot_timing60(folder)
% 上图展示已施加转速、估计和拒发区间，下图同时计入正确、错误和未发布的全部机会。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
b=jsondecode(fileread(fullfile(folder,'timing60_blind.json')));key=jsondecode(fileread(fullfile(folder,'timing60_key.json')));
s=jsondecode(fileread(fullfile(folder,'timing60_protocol.json')));q=jsondecode(fileread(fullfile(folder,'timing60_scoreboard.json')));
id=q.native.blind_id;k=key.rows([key.rows.id]==id);r=b.rows([b.rows.id]==id);[idx,m]=timing60_schedule(s,k.sequence);
truth=(idx-1-s.rate_grid_radius)*s.speed_increment_mrad_s; t=b.frame_time_s(:);dt=1/s.frame_rate_Hz;
cross=find((0:numel(t)-1)'>=m.event_frame0(2) & truth<0,1);
ms=1000*(t-(cross-1)*dt); rate=r.rate_mrad_s;strict=bitget(uint8(r.publish_bits),3)>0;
ink=[.10 .14 .18];blue=[.02 .30 .53];orange=[.78 .32 .06];green=[.13 .48 .36];
f=figure('Visible','off','Color','white','Position',[100 90 1150 735]);closePlot=onCleanup(@()close(f)); %#ok<NASGU>
tl=tiledlayout(f,2,1,'TileSpacing','compact','Padding','compact');ax=nexttile(tl);hold(ax,'on');
clip=ms>=-60 & ms<=210;gap=clip & ~strict;start=find(diff([false;gap])==1);stop=find(diff([gap;false])==-1);
for j=1:numel(start)
    a=ms(start(j));z=ms(stop(j))+1000*dt;
    fill(ax,[a z z a],[-.55 -.55 .52 .52],[.92 .90 .85],'EdgeColor','none','HandleVisibility','off');
end
h(1)=stairs(ax,ms(clip),truth(clip),'--','Color',ink,'LineWidth',1.5);
h(2)=plot(ax,ms(clip),rate(clip,1),'Color',blue,'LineWidth',1.4);
h(3)=plot(ax,ms(clip),rate(clip,2),'Color',orange,'LineWidth',1.7);
xline(ax,0,':','Color',ink,'HandleVisibility','off');yline(ax,0,':','Color',ink,'HandleVisibility','off');
xlim(ax,[-60 210]);ylim(ax,[-.55 .52]);title(ax,'一次斜坡反转，阴影为严格同号门拒发的时段','Color',ink);
xlabel(ax,'相对物理转速首次转负 (ms)');ylabel(ax,'角速率 (mrad/s)');legend(ax,h,{'物理输入','80 ms 窗','240 ms 窗'},'Location','southwest','Orientation','horizontal');
ax2=nexttile(tl);hold(ax2,'on');pol={'short80','long240','agree','agree_or_quiet'};labels={'80 ms','240 ms','严格同号','同号或双近零'};
group={'step_reverse','ramp_reverse','low_step_settled','zero_steady'};names={'阶跃反转','斜坡反转','±0.03 稳定段','持续零速'};
v=zeros(16,3);pos=zeros(16,1);xt={};
for g=1:4
    for j=1:4
        p=(g-1)*4+j;x=q.groups.(group{g}).(pol{j});pos(p)=(g-1)*5+j;
        % 零速用绝对误差评分，其余用方向加绝对误差；三档颜色的分母相同。
        v(p,:)=100*[x.passed,x.issued-x.passed,x.withheld]/x.opportunities;xt{end+1}=labels{j}; %#ok<AGROW>
    end
    text(ax2,(g-1)*5+2.5,107,names{g},'HorizontalAlignment','center','FontWeight','bold','Color',ink);
end
bars=bar(ax2,pos,v,.78,'stacked','EdgeColor','none');bars(1).FaceColor=green;bars(2).FaceColor=[.75 .30 .11];bars(3).FaceColor=[.74 .76 .78];
xticks(ax2,pos);xticklabels(ax2,xt);xtickangle(ax2,26);ylim(ax2,[0 113]);xlim(ax2,[0 20]);yticks(ax2,0:20:100);
ylabel(ax2,'占全部可评分帧 (%)');title(ax2,'同一批记录，按全部机会统计','Color',ink);
legend(ax2,bars,{'已发且达标','已发未达标','拒发'},'Location','southoutside','Orientation','horizontal');
title(tl,'五电极闭环双窗盲测  |  56 条轨迹','Color',ink);
set([ax ax2],'Color','white','XColor',ink,'YColor',ink,'FontName','Microsoft YaHei','YGrid','on','GridAlpha',.13);
set(findall(f,'Type','text'),'FontName','Microsoft YaHei');set(findall(f,'Type','legend'),'Color','white','TextColor',ink,'FontName','Microsoft YaHei');
exportgraphics(f,fullfile(folder,'timing60_gates.png'),'Resolution',145,'BackgroundColor','white');
end
