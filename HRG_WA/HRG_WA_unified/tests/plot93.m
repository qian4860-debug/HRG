function plot93(dest)
% All panels use native M2 carrier cases. Main scorer uses unrounded data.
if nargin<1,dest=fileparts(mfilename('fullpath'));end
loadtwo=@(key)[readtable(fullfile(dest,[key '93_200.csv']));readtable(fullfile(dest,[key '93_256.csv']))];
P=loadtwo('pairs');D=loadtwo('events');
C=[.19 .32 .48;.03 .55 .49];f=figure('Visible','off','Color','white','Position',[30 30 1170 805]);
cleanup=onCleanup(@()close(f));tiledlayout(f,2,2,'Padding','compact','TileSpacing','compact');
sgtitle('WA93   |   Dual-chain TDM   /   50 and 100 mHz','FontWeight','bold','FontSize',17);
nexttile;Z=zeros(4,2);
for g=7:10
 for a=0:1
    x=P.zero(P.g==g & P.track==a);Z(g-6,a+1)=sqrt(mean(x.^2));
 end
end
bars(Z,{'Reversal','Shift','Ramp + shift','Control'},'Zero-rate RMS (urad/s)',...
    'Differential pole perturbations',{'Frozen','Tracking'},'northeast');set(gca,'YScale','log');ylim([.1 1600]);
yline(2,':','2','HandleVisibility','off');
nexttile;z=P(P.g<=6,:);x=z.scalePct(z.ef==0);y=z.scalePct(z.ef==1);w=z.g(z.ef==0)<=3;
hold on;plot([-9 9],[-9 9],':','Color',[.5 .5 .5],'HandleVisibility','off');
rectangle('Position',[-2 -2 4 4],'EdgeColor',[.83 .38 .15],'LineStyle','--');
scatter(x(w),y(w),52,C(1,:),'filled');scatter(x(~w),y(~w),52,C(2,:),'filled');
lim=max(ceil(max(abs([x;y]))+1),4);xlim([-lim lim]);ylim([-lim lim]);grid on;
xlabel('Ordinary DAC (%)');ylabel('Residue feedback (%)');title('Scale error   /   24 matched groups');
legend('53.4375 deg','Other angles','Location','northwest','Box','off');
nexttile;Z=zeros(3,2);
for g=1:3
 q=z(z.g==g,:);Z(g,:)=[sum(3400-q.oldGood),sum(3400-q.good)];
end
bars(Z,{'Constant','+20 C/s','-20 C/s'},'Missed or incorrect frames',...
    '53.4375 deg   /   steady motion',{'WA92','WA93'},'northwest');
text((1:3)+.14,120*ones(1,3),{'0','0','0'},'Color',C(2,:),'FontWeight','bold');
nexttile;Z=zeros(4,2);
for k=1:4
 for j=1:2
   Z(k,j)=mean(D.stable50_ms(D.algorithm==91+j & D.event==k));
 end
end
bars(Z,{'+ to -','Stop','Restart','- to +'},'Mean latency (ms)',...
    'First 50 ms of uninterrupted correct output',{'WA92','WA93'},'northeast');
ylim([0 max(Z(:))*1.32]);
exportgraphics(f,fullfile(dest,'result93.png'),'Resolution',145);
function bars(z,names,unit,head,keys,pos)
    hbars=bar(z,'grouped');
    for col=1:2,hbars(col).FaceColor=C(col,:);hbars(col).EdgeColor='none';end
    grid on;xticks(1:numel(names));xticklabels(names);ylabel(unit);title(head);
    legend(keys,'Box','off','Location',pos);
end
end
