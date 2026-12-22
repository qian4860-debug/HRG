function plot8788(dest)
% 仅重绘本轮评分表。对数轴显示绝对值，保留符号与发布数在原表。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
read=@(n)readtable(fullfile(dest,[n '8788.csv']),'VariableNamingRule','preserve');
T=read('cases');P=read('pairs');H=read('harmonics');
fig=figure('Visible','off','Color','w','Position',[50 50 1290 850]);
clean=onCleanup(@()close(fig));
set(fig,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei',...
    'DefaultAxesFontSize',11,'DefaultAxesBox','off','DefaultAxesYGrid','on','DefaultAxesGridAlpha',.12);
tl=tiledlayout(fig,2,2,'TileSpacing','compact','Padding','compact');
navy=[.06 .23 .37];teal=[.00 .48 .48];rust=[.79 .30 .12];cols=[navy;teal;rust];
nexttile(tl);hold on
for j=[2 3 8]
    color=cols(min(3,j-1),:);z=H(H.arch==j,:);[~,ix]=ismember([7 8 1 5 6],z.code);y=z.H4(ix);
    plot(1:5,y,'-o','Color',color,'MarkerFaceColor','w','LineWidth',2);
end
set(gca,'YScale','log','XTick',1:5,'XTickLabel',{'仅电子','换链均衡','综合失配','切换均衡','加接收先验'});
xlim([.8 5.2]);ylim([.05 1e5]);ylabel('4β 幅值  (μrad)');title('01    双链读出     |     八个初始驻波角','FontSize',13);
legend({'分时异端','分时同端','异端加预测'},'Location','south','Orientation','horizontal','Box','off');
nexttile(tl);hold on
for j=[2 3 8]
    z=P(P.arch==j,:);[~,ix]=ismember([0 5 6 15],z.code);x=find(ix>0);y=abs(z.zero(ix(x)));
    plot(x,max(1e-3,y),'-o','MarkerFaceColor','w','Color',cols(min(3,j-1),:),'LineWidth',2);
end
set(gca,'YScale','log','XTick',1:4,'XTickLabel',{'对称直通','切换均衡','接收先验','驱检先验'});
yline(10,':','10 μrad/s','Color',rust,'FontSize',10);
xlim([.8 4.2]);ylim([.01 1e5]);ylabel('静止输出绝对值  (μrad/s)');title('02    原标定迁移     |     第 2 秒拟合斜率','FontSize',13);
nexttile(tl);hold on
for k=1:3
    js=[5 7 7];id=[0 1 5 6 92];if k==2,id=[100 101 102 103 105];end
    z=T(T.arch==js(k),:);[~,ix]=ismember(id,z.id);
    plot(1:5,abs(z.bias_urad(ix)),'-o','MarkerFaceColor','w','Color',cols(k,:),'LineWidth',2);
end
set(gca,'YScale','log','XTick',1:5,'XTickLabel',{'对称','综合失配','七帧滤波','接收先验','1 pC 注入'});
xlim([.8 5.2]);ylim([1 1e4]);ylabel('平均角差绝对值  (μrad)');title('03    同端单链     |     末 32 帧角差','FontSize',13);
legend({'Hann','标称投影','二阶投影'},'Location','south','Orientation','horizontal','Box','off');
nexttile(tl);
ix=[2 0;2 5;2 15;8 15;5 5;7 15];Y=zeros(size(ix,1),3);
for k=1:size(ix,1)
    a=P(P.arch==ix(k,1)&P.code==ix(k,2),:);Y(k,:)=[a.good a.reverse 3400-a.good-a.reverse]/34;
end
h=barh(Y,'stacked','EdgeColor','none');h(1).FaceColor=teal;h(2).FaceColor=rust;h(3).FaceColor=[.81 .85 .88];
set(gca,'YDir','reverse','YTick',1:6,'YTickLabel',{'异端双链·对称','异端双链·均衡','异端双链·驱检','异端双链·驱检预测','同端单链·Hann','同端单链·D2 驱检'});
xlim([0 100]);xlabel('正反向合计 3,400 帧  (%)');title('04    ±10 μrad/s     |     方向发布','FontSize',13);
legend({'正确','反向','未发布'},'Location','southoutside','Orientation','horizontal','Box','off');
title(tl,'第 87、88 号    /    电极切换与单链分时的载波闭环对照','FontName','Microsoft YaHei','FontSize',17,'Color',navy);
subtitle(tl,'6.8 kHz   ·   25 °C   ·   16 位行为级 ADC   ·   先验来自合成台架   ·   方向由 #85D 回放评分',...
    'FontName','Microsoft YaHei','FontSize',11,'Color',[.27 .32 .38]);
exportgraphics(fig,fullfile(dest,'overview8788.png'),'Resolution',130);
end
