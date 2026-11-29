function plot_timing61(folder)
% 将同一帧的连续长窗数值与已确认方向叠在一起，下图的四类状态覆盖全部评分机会。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
b=jsondecode(fileread(fullfile(folder,'timing61_blind.json')));keys=jsondecode(fileread(fullfile(folder,'timing61_key.json')));
q=jsondecode(fileread(fullfile(folder,'timing61_scoreboard.json')));s=jsondecode(fileread(fullfile(folder,'timing61_protocol.json')));
% 通过原生回执的匿名编号选取弱速轨迹。
id=q.native_parity(strcmp({q.native_parity.family},'step10')).id;k=keys.rows([keys.rows.id]==id);
r=b.rows([b.rows.id]==id);t=b.t(:);long=r.rate_pair(:,2);known=logical(bitget(uint8(r.direction_bits(:)),4));
tx=[0 k.edges0(:)'/s.frame_rate_Hz s.holdout.frames/s.frame_rate_Hz];truth=[0 .01 -.01 0 0]*k.polarity;
blue=[.02 .29 .54];green=[.13 .48 .37];orange=[.78 .31 .07];ink=[.10 .14 .18];gray=[.72 .76 .79];
f=figure('Visible','off','Color','white','Position',[80 80 1160 730]);cl=onCleanup(@()close(f)); %#ok<NASGU>
tl=tiledlayout(f,2,1,'TileSpacing','compact','Padding','compact');ax=nexttile(tl);hold(ax,'on');
view=[.30 tx(end)];Z=q.calibration_limits_D_Z_mrad_s(2);
fill(ax,[view(1) view(2) view(2) view(1)],[-Z -Z Z Z],[.92 .94 .95],'EdgeColor','none','HandleVisibility','off');
h(1)=stairs(ax,tx,truth,'--','Color',ink,'LineWidth',1.45);
h(2)=plot(ax,t,long,'Color',blue,'LineWidth',1.35);h(3)=plot(ax,t(known),long(known),'.','Color',orange,'MarkerSize',5);
xlim(ax,view);ylim(ax,[-.067 .067]);ylabel(ax,'角速率 (mrad/s)');xlabel(ax,'物理时间 (s)');
title(ax,'±0.01 mrad/s 代表轨迹，阴影为静止标定的长窗幅值区间','Color',ink);
legend(ax,h,{'物理输入','全部有效长窗值','方向已确认的帧'},'Location','southwest','Orientation','horizontal');
ax2=nexttile(tl);hold(ax2,'on');groups={'zero_steady','step10_steady','step30_steady','step60_steady'};
names={'持续静止','±0.01','±0.03','±0.06 mrad/s'};pol={'fixed_long','calibrated_hard','calibrated_tag'};labels={'长窗','硬拒发','带状态'};
pos=zeros(12,1);v=zeros(12,4);
for i=1:4
    for j=1:3
        z=q.groups.(groups{i}).(pol{j});n=3*(i-1)+j;pos(n)=4*(i-1)+j;
        v(n,:)=100*[z.correct_confirmed,z.wrong_confirmed+z.false_direction_at_zero,z.numeric_pending,z.no_numeric]/z.opportunities;
    end
    text(ax2,4*(i-1)+2,107,names{i},'Color',ink,'FontWeight','bold','HorizontalAlignment','center');
end
bars=bar(ax2,pos,v,.77,'stacked','EdgeColor','none');colors=[green;orange;[.34 .58 .76];gray];
for j=1:4,bars(j).FaceColor=colors(j,:);end
xticks(ax2,pos);xticklabels(ax2,repmat(labels,1,4));xlim(ax2,[0 16]);ylim(ax2,[0 114]);yticks(ax2,0:20:100);
ylabel(ax2,'占全部可评分帧 (%)');title(ax2,'数值可用与方向可信分别计数','Color',ink);
legend(ax2,bars,{'方向正确','方向错误或静止时宣向','有数值，方向待定','无数值'},'Location','southoutside','Orientation','horizontal');
title(tl,'静止标定后的方向状态盲测','Color',ink);set([ax ax2],'Color','white','YGrid','on','GridAlpha',.12,'XColor',ink,'YColor',ink,'FontName','Microsoft YaHei');
set(findall(f,'Type','text'),'FontName','Microsoft YaHei');set(findall(f,'Type','legend'),'Color','white','TextColor',ink,'FontName','Microsoft YaHei');
exportgraphics(f,fullfile(folder,'timing61_status.png'),'Resolution',145,'BackgroundColor','white');
end
