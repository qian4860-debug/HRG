function plot_timing56_zero(folder)
% 从独立记分板绘制后窗零速读数；每一横坐标的两点共用相同电子噪声与真实采样时差。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
d=jsondecode(fileread(fullfile(folder,'timing56_scoreboard.json')));
profiles=[0 0;0 1;0 -1;1 0;-1 0;1 1;-1 -1;0 8];
labels={'(0,0)','(0,1)','(0,−1)','(1,0)','(−1,0)','(1,1)','(−1,−1)','(0,8)'};
f=figure('Visible','off','Color','white','Position',[80 80 1020 690]);
closeFigure=onCleanup(@()close(f)); %#ok<NASGU>
t=tiledlayout(f,2,2,'TileSpacing','compact','Padding','compact');
rows=d.cases(:)'; rows=rows(arrayfun(@(r)r.window_s(1)>.1,rows));
ymax=.3;
for r=rows(:)'
    ymax=max([ymax abs(r.raw.rates_mrad_s(2)) abs(r.corrected.rates_mrad_s(2))]);
end
ymax=ceil(1.05*ymax*4)/4;
for bits=[12 16]
    for beta=[28.125 61.875]
        ax=nexttile(t); hold(ax,'on');
        fill(ax,[.55 8.45 8.45 .55],[-.25 -.25 .25 .25],[.87 .94 .88],'EdgeColor','none','HandleVisibility','off');
        yline(ax,0,':','HandleVisibility','off'); legendItems=gobjects(2,1);
        for j=1:8
            r=rows([rows.bits]==bits & [rows.beta_deg]==beta & arrayfun(@(x)isequal(x.offset_16(:)',profiles(j,:)),rows));
            assert(isscalar(r));
            z=[r.raw.rates_mrad_s(2),r.corrected.rates_mrad_s(2)];
            x=j+[-.09 .09]; plot(ax,x,z,'-','Color',[.7 .7 .7],'HandleVisibility','off');
            legendItems(1)=plot(ax,x(1),z(1),'o','MarkerFaceColor',[.76 .35 .15],'MarkerEdgeColor',[.76 .35 .15]);
            legendItems(2)=plot(ax,x(2),z(2),'d','MarkerFaceColor',[.12 .32 .53],'MarkerEdgeColor',[.12 .32 .53]);
        end
        set(ax,'Color','white','XColor',[.15 .15 .15],'YColor',[.15 .15 .15], ...
            'XLim',[.55 8.45],'YLim',[-ymax ymax],'XTick',1:8,'XTickLabel',labels,'YGrid','on');
        title(ax,sprintf('%d 位 ADC · 初角 %.3f°',bits,beta),'Color','black');
        ylabel(ax,'零速读数 (mrad/s)');
        if bits==16, xlabel(ax,'(X, Y) 延迟 / 十六分之一拍'); end
        if bits==12 && beta<30, legend(ax,legendItems,{'校准前','冻结相位校准后'},'Location','best','TextColor','black','Color','white'); end
    end
end
title(t,'零速盲测 · 160–240 ms · 绿色区域为 ±0.25 mrad/s','Color','black');
exportgraphics(f,fullfile(folder,'timing56_zero.png'),'Resolution',145);
end
