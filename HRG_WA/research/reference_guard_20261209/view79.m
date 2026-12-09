function view79(cid,row,project,folder,savePlot)
% 一键查看三种模式在同一物理波形上的输出。默认第78号9.375°反号低速、+5 mrad毛刺。
% 在第79号目录输入 view79 或 view79(51,1)。每个根输入独立馈入，三个模式均从冷启动运行。
arguments
    cid (1,1) double {mustBeInteger,mustBePositive}=6
    row (1,1) double {mustBeInteger,mustBePositive}=3
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    savePlot (1,1) logical=false
end
q=jsondecode(fileread(fullfile(folder,'timing79_cases.json')));event=q.cases(cid);source=q.sensors(event.sensor);
assert(row<=12)
[az,s3,phi,ref,valid,raw,z,~]=load79_case(project,folder,source,event,row);
m='hrg_wa79_native';file=fullfile(folder,[m '.slx']);
if ~bdIsLoaded(m)
    load_system(file)
    g=onCleanup(@()close_system(m,0));
else
    assert(strcmpi(get_param(m,'FileName'),file) && strcmp(get_param(m,'Dirty'),'off'),'Please save and close the open model first.')
end
tick=(0:numel(az)-1)';t=tick/1700;
ds=Simulink.SimulationData.Dataset;
ds=ds.addElement(timeseries(az,tick),'az4_rad');
ds=ds.addElement(timeseries(s3,tick),'s3_norm');
ds=ds.addElement(timeseries(phi,tick),'phi2_rad');
ds=ds.addElement(timeseries(ref,tick),'ref_df_mHz');
ds=ds.addElement(timeseries(valid,tick),'ref_valid');
ds=ds.addElement(timeseries(raw,tick),'raw_angle_rad');
visible='on';if savePlot,visible='off';end
f=figure('Visible',visible,'Color','w','Position',[25 40 1220 865]);
if isprop(f,'Theme'),f.Theme='light';end
set(f,'DefaultAxesFontName','Microsoft YaHei','DefaultTextFontName','Microsoft YaHei','DefaultAxesFontSize',11)
l=tiledlayout(f,4,1,'Padding','loose','TileSpacing','compact');
title(l,sprintf('参考故障与方向发布  |  场景 %d，轨迹 %d，注入 %+.1f mrad',cid,row,event.amp),'FontSize',16)
ax=gobjects(4,1);
for i=1:4,ax(i)=nexttile(l);hold(ax(i),'on');grid(ax(i),'on');end
ref(valid==0)=nan;
stairs(ax(1),t,ref,'Color',[.2 .32 .48],'LineWidth',1.5)
ylabel(ax(1),'参考频差 (mHz)')
names={'固定权重','首段隔离','反号确认'};
colors=[.75 .28 .08;.02 .48 .37;.20 .33 .72];
% 第二幅为分行可用标志，第三幅是长窗估计，最下方的0包括待确认和不可用。
for mode=0:2
    in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(numel(t)-1));
    in=in.setVariable('guardMode',mode,'Workspace',m);o=sim(in.setExternalInput(ds));
    ok=double(o.yout.getElement(2).Values.Data(:));
    slow=double(o.yout.getElement(11).Values.Data(:));
    dir=double(o.yout.getElement(12).Values.Data(:));
    col=colors(mode+1,:);
    stairs(ax(2),t,ok+2*(2-mode),'Color',col,'LineWidth',1.5)
    plot(ax(3),t,1000*slow,'Color',col,'LineWidth',1.35,'DisplayName',names{mode+1})
    stairs(ax(4),t,dir+3*(2-mode),'Color',col,'LineWidth',1.5)
end
yticks(ax(2),0:5);yticklabels(ax(2),{'停','反号确认 · 可用','停','首段隔离 · 可用','停','固定权重 · 可用'});ylim(ax(2),[-.3 5.3]);
ylabel(ax(3),'480 ms 速率 (µrad/s)')
for v=[-1 1],yline(ax(3),v*1000*z,'--','Color',[.4 .4 .4],'HandleVisibility','off');end
legend(ax(3),'Location','northeastoutside')
yticks(ax(4),-1:7);yticklabels(ax(4),{'−1','反号确认 · 0','+1','−1','首段隔离 · 0','+1','−1','固定权重 · 0','+1'})
ylim(ax(4),[-1.3 7.3]);xlabel(ax(4),'时间 (s)')
linkaxes(ax,'x')
if event.event>=0
    t0=event.event/1700;
    for i=1:4,xline(ax(i),t0,':','Color',[.35 .35 .35],'HandleVisibility','off');end
    xlim(ax(1),[max(0,t0-.55) min(t(end),t0+1.8)])
else
    xlim(ax(1),[0 t(end)])
end
if savePlot
    exportgraphics(f,fullfile(folder,sprintf('timing79_case%d_row%d.png',cid,row)),'Resolution',115)
    close(f)
end
end
