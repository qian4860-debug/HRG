function plot89(dest)
if nargin<1,dest=fileparts(mfilename('fullpath'));end
P=readtable(fullfile(dest,'pairs89.csv'));assert(isequal(P.id,(1:46)'));
M=readtable(fullfile(dest,'mechanism89.csv'));
x=(0:7)*11.25;ref=[40 41 1 42:46];test=[27 28 13 29:33];
f=figure('Visible','off','Color','w','Position',[100 100 1160 770]);done=onCleanup(@()close(f));
tiledlayout(2,2,'TileSpacing','compact','Padding','compact');
blue=[.05 .37 .62];orange=[.84 .35 .10];gray=[.34 .39 .45];
nexttile;v=[8 11 12 38 36 13 19 37 20];
semilogy(1:9,abs(P.zero(v)),'o','Color',blue,'MarkerFaceColor',blue,'MarkerSize',7);hold on
yline(2,'--','2 \murad/s','Color',orange);grid on;xlim([.5 9.5]);ylim([.01 2e5]);
xticks(1:9);xticklabels({'Raw','Tx','Rx','Ratio','Tone','Joint','No align*','Tone*','Joint*'});xtickangle(28)
ylabel('Absolute bias (\murad/s)');title('A   Fixed dual chain   |   * two extra ADC ticks on B')
nexttile;ii=[2 5 6 7 38];[~,loc]=ismember(ii,M.id);
b=bar([M.predicted(loc) M.deltaMech(loc)]);b(1).FaceColor=gray;b(2).FaceColor=blue;
xticklabels({'H7','Double','Pole swap','Full swap','Ratio'});grid on
legend({'Phase model','Carrier simulation'},'Location','southoutside','Orientation','horizontal');
ylabel('\Delta mechanical rate (\murad/s)');title('B   Feedback contribution relative to symmetric direct')
nexttile;plot(x,P.zero(ref),'-o','Color',gray,'LineWidth',2);hold on
plot(x,P.zero(test),'--x','Color',orange,'LineWidth',1.6,'MarkerSize',9)
yline(2,':');yline(-2,':');grid on;xticks(x);xlim([-2 81])
legend({'Symmetric','Joint'},'Location','southwest');xlabel('Initial angle (deg)');ylabel('Signed bias (\murad/s)')
title('C   Same angle, same navigation coefficients')
nexttile;b=bar([P.good(ref) P.good(test)]*100/3400);b(1).FaceColor=gray;b(2).FaceColor=orange;grid on
xticklabels(string(x));ylim([0 110]);xlabel('Initial angle (deg)');ylabel('Correct direction (% of 3400 frames)');
title('D   Both motion signs   |   \pm10 \murad/s')
sgtitle('Experiment 89    /    M2    /    25 ^\circC    /    1 to 2 s','FontWeight','bold');
exportgraphics(f,fullfile(dest,'result89.png'),'Resolution',140);
end
