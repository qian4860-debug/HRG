function plot_paired_gains(folder)
% 从同种子整轨的实际正、负输出重算后窗增益。每个点是一对仿真，透明带为 ±5%。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
data=jsondecode(fileread(fullfile(folder,'adc_noise_dither.json'))); r=data.rows;
arms=["clean","noise","dither","both"]; angles=[28.125,5.625];
colors=[.12 .30 .49;.77 .30 .12]; markers={'o','d'};
fig=figure('Visible','off','Color','white','Position',[100 80 1050 720]);
guard=onCleanup(@()close(fig)); %#ok<NASGU>
tl=tiledlayout(fig,2,2,'TileSpacing','compact','Padding','compact');
for bit=[12 16]
    for speed=[.3 1]
        ax=nexttile(tl);hold(ax,'on');
        fill(ax,[.5 4.5 4.5 .5],[.95 .95 1.05 1.05],[.86 .94 .87],'EdgeColor','none','HandleVisibility','off');
        yline(ax,1,':','Color',[.35 .4 .35],'HandleVisibility','off'); handles=gobjects(1,2);
        for j=1:2
            for k=1:4
                sel=r([r.bits]==bit & [r.beta_deg]==angles(j) & string({r.arm})==arms(k));
                plus=sel([sel.truth_mrad_s]==speed); minus=sel([sel.truth_mrad_s]==-speed);
                for i=1:numel(plus)
                    n=minus([minus.rep]==plus(i).rep);
                    gain=(plus(i).corrected_rate_mrad_s(2)-n.corrected_rate_mrad_s(2))/(2*speed);
                    x=k+(j-1.5)*.18+.025*(i-(numel(plus)+1)/2);
                    handles(j)=plot(ax,x,gain,markers{j},'Color',colors(j,:), ...
                        'MarkerFaceColor',colors(j,:),'MarkerSize',5);
                end
            end
        end
        set(ax,'Color','white','XColor',[.12 .12 .12],'YColor',[.12 .12 .12], ...
            'XLim',[.5 4.5],'XTick',1:4,'XTickLabel',{'无注入','电压噪声','均匀抖动','两者叠加'},'GridColor',[.7 .7 .7]);
        grid(ax,'on'); ylabel(ax,'成对增益');
        title(ax,sprintf('%d 位  ·  ±%g mrad/s',bit,speed),'Color','black');
        if bit==12 && speed==.3
            legend(ax,handles,{'28.125°','5.625°'},'Location','best','Color','white','TextColor','black');
        end
    end
end
title(tl,'160–240 ms 窗口的成对增益 · 同种子正负输入','Color','black');
exportgraphics(fig,fullfile(folder,'paired_gains.png'),'Resolution',150);
end
