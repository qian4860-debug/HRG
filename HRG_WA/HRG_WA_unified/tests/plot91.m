function plot91(dest)
% 数值证据来自 CSV，不参与任何拟合或评分。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
P=readtable(fullfile(dest,'pairs91.csv'));X=readtable(fullfile(dest,'transfer91.csv'));
f=figure('Visible','off','Color','w','Position',[10 10 1160 710]);guard=onCleanup(@()close(f));
tl=tiledlayout(f,2,2,'Padding','compact','TileSpacing','compact');
ink=[.08 .25 .43];teal=[.02 .49 .43];amber=[.8 .31 .07];
for n=[200 256]
    a=P(P.n==n & P.id>=2 & P.id<=11,:);[a,i]=sortrows(a,'beta');
    b=X(X.n==n & X.id>=2 & X.id<=11,:);b=b(i,:);
    ax=nexttile(tl);hold(ax,'on');
    plot(a.beta,a.zero,'o-','Color',ink,'LineWidth',1.65);
    plot(b.beta,b.zero,'s-','Color',teal,'LineWidth',1.65);
    yline(2,'--','Color',amber);yline(-2,'--','Color',amber);
    xlim([0 90]);ylim([-40 40]);xticks(0:15:90);grid on;
    title(sprintf('%.4f MSPS   /   zero rate',n*6800/1e6));
    ylabel('Residual (\murad/s)');xlabel('Initial angle (deg)');
    legend({'Frozen fit','Static trim'},'Location','southwest','Box','off');
end
ax=nexttile(tl);hold(ax,'on');
for n=[200 256]
    b=X(X.n==n & X.id>=2 & X.id<=11,:);b=sortrows(b,'beta');
    if n==200,col=ink;else,col=teal;end
    plot(b.beta,100*b.good/3400,'o-','LineWidth',1.6,'Color',col);
end
yline(100,'--','Color',amber);xlim([0 90]);ylim([60 103]);xticks(0:15:90);grid on;
legend({'N200','N256'},'Location','southwest','Box','off');
xlabel('Initial angle (deg)');ylabel('Correct motion frames (%)');title('After trim   /   target 100%');
ax=nexttile(tl);hold(ax,'on');I=readtable(fullfile(dest,'isolate91_200.csv'),'TextType','string');
z=I.omega==0 & I.id~=2;I=I(z,:);J=zeros(4,2);
for k=1:2
    id=15+4*k;J(k,1)=X.zero(X.n==200 & X.id==id);
    J(k,2)=I.rate(I.id==id & I.variant=="short");
    for j=1:2,J(k+2,j)=I.rate(I.id==id & I.beta==45 & I.lagFrames==176-6*j);end
end
bb=bar(J);bb(1).FaceColor=ink;bb(2).FaceColor=teal;
xticks(1:4);xticklabels({'22.5 heat','22.5 cool','45 heat','45 cool'});ylim([-60 60]);grid on;
ylabel('Residual (\murad/s)');title('N200   /   20 degC/s ramps, after trim');
legend({'170 frames','164 frames'},'Location','northoutside','Orientation','horizontal','Box','off');
title(tl,'WA91    |    Static calibration transfer and direction coverage','Color',ink,'FontSize',16);
exportgraphics(tl,fullfile(dest,'result91.png'),'Resolution',140);
end
