function plot92(dest)
% 只读 CSV。按单表中心、运动发布及早窗显示工程门限。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
P=table;Q=table;
for n=[200 256]
    f=sprintf('pairs92_%d.csv',n);
    P=[P;readtable(fullfile(dest,f))]; %#ok<AGROW>
    Q=[Q;readtable(fullfile(dest,'EF92',f))]; %#ok<AGROW>
end
c=[.10 .28 .46;.05 .51 .47];orange=[.84 .34 .09];
fig=figure('Visible','off','Color','w','Position',[10 10 1110 690]);done=onCleanup(@()close(fig));
tl=tiledlayout(fig,2,2,'TileSpacing','compact','Padding','compact');
nexttile(tl);hold on;
for k=1:2
    a=P(P.unit==50*k,:);
    y=sqrt(mean([a.base a.static a.thermal a.joint a.zero].^2));
    semilogy(1:5,y,'o-','LineWidth',1.8,'Color',c(k,:),'MarkerFaceColor','w');
end
set(gca,'YScale','log');xticks(1:5);xticklabels({'Prior','Static','Thermal','Phase','Scale'});
xlim([.8 5.2]);ylim([.75 120]);grid on;ylabel('RMS (\murad/s)');legend('50 mHz','100 mHz','Location','southwest');
title('Zero-rate residual across 32 holdouts per head');
nexttile(tl);hold on;
for k=1:2
    a=P(P.unit==50*k,:);
    scatter(a.zero,(a.scale-1)*100,35,c(k,:),'filled','MarkerFaceAlpha',.8);
end
rectangle('Position',[-2 -2 4 4],'EdgeColor',orange,'LineWidth',1.5,'LineStyle','--');
grid on;xlim([-5 5]);ylim([-9 9]);xlabel('Zero-rate residual (\murad/s)');ylabel('Scale error (%)');
title('Two numerical gates   /   motion scored separately');
nexttile(tl);a=[P.legacyGood P.good P.earlyGood];
v=zeros(4,3);
for k=1:4,v(k,:)=sum(a((k-1)*16+(1:16),:))/544;end
barset=bar(v);barset(1).FaceColor=c(1,:);barset(2).FaceColor=c(2,:);barset(3).FaceColor=[.70 .75 .78];
xticklabels({'200 / 50','200 / 100','256 / 50','256 / 100'});ylabel('Correct frames (%)');ylim([0 106]);grid on;
legend('Legacy','New','New, early','Location','south','Orientation','horizontal');
title('Low-speed direction   /   N and split (mHz)');
nexttile(tl);hold on;
for k=1:2
    I=P.unit==50*k;scatter(100*(P.scale(I)-1),100*(Q.scale(I)-1),32,c(k,:),'filled','MarkerFaceAlpha',.75);
end
lim=ceil(max(3,100*max(abs([P.scale;Q.scale]-1))))+1;
xlim([-lim lim]);ylim([-lim lim]);plot([-lim lim],[-lim lim],'--','Color',[.5 .5 .5]);
yline(2,'--','Color',orange);yline(-2,'--','Color',orange);grid on;
xlabel('Ordinary DAC error (%)');ylabel('Error-feedback DAC error (%)');title('Paired scale errors   /   same calibration');
title(tl,'WA92    |    Dual-chain TDM, 64 held-out triplets','Color',c(1,:),'FontSize',16);
exportgraphics(tl,fullfile(dest,'result92.png'),'Resolution',140);
end
