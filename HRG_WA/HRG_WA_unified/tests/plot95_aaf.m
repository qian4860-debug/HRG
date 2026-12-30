function plot95_aaf(dest)
% 从扫频表绘制容差及假时延边界。
% Through-zero phase and delay sensitivity in the requested +/-2% band.
if nargin<1,dest=fileparts(mfilename('fullpath'));end
R=readtable(fullfile(dest,'aaf95_sweep.csv'),'TextType','string');
fig=figure('Visible','off','Color','w','Position',[100 100 1160 700]);
guard=onCleanup(@()close(fig));
layout=tiledlayout(fig,2,3,'TileSpacing','compact','Padding','compact');
title(layout,'Dual-tone correction with a fixed nominal Butterworth corner');
for row=1:2
    for fc=[120 200 300]
        ax=nexttile(layout); hold(ax,'on'); grid(ax,'on');
        for mode=["common","opposite","Aonly","Bonly"]
            w=R(R.nominal_kHz==fc & (R.pattern==mode|R.pattern=="nominal"),:);
            d=w.tolA_pct; if mode=="Bonly",d=w.tolB_pct;end
            if row==1
                v=w.diffErrEnd_mrad; threshold=.05; unit='CV phase error (mrad)'; top=3;
            else
                v=max(abs(w.tauA_ns),abs(w.tauB_ns)); threshold=2; unit='Max absolute apparent delay (ns)'; top=60;
            end
            [d,k]=sort(d); keep=abs(d)<=2;
            plot(ax,d(keep),v(k(keep)),'LineWidth',1.3,'DisplayName',char(mode));
        end
        set(ax,'YScale','log','XLim',[-2 2]); ylim(ax,[threshold/100 top]);
        yline(ax,threshold,'--','Color',[.7 .1 .15],'LineWidth',1.3,'DisplayName','limit');
        title(ax,sprintf('%d kHz',fc)); if fc==120,ylabel(ax,unit);end
        if row==2,xlabel(ax,'Corner shift (%)');end
        if row==1&&fc==120,legend(ax,'Location','southwest','FontSize',8);end
    end
end
subtitle(layout,'Both-channel, opposite-sign and single-channel shifts. Coincident delay curves overlap. Nominal lies below scale.');
print(fig,fullfile(dest,'aaf95_boundary.svg'),'-dsvg','-painters');
end
