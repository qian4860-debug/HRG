function report=demo81(project,folder,mode)
% demo81() 在本目录运行，默认将两张 PNG 存到本文件旁。桌面模式同时显示。
% demo81(project,folder,'show') 仅显示，'png' 仅导出，'both' 显示并导出。
% project 为 HRG_WA 根目录。#80 用归档 MATLAB 算法，#81 用原生 SLX。
here=fileparts(mfilename('fullpath'));
if nargin<1 || isempty(project)
    project=fileparts(fileparts(here));
    if ~isfolder(fullfile(project,'research','reference_guard_20261209')), project=[]; end
end
if nargin<2 || isempty(folder), folder=here; end
if nargin<3 || isempty(mode)
    mode='png';
    if usejava('desktop'), mode='both'; end
end
mode=validatestring(mode,{'png','show','both'});
if ~strcmp(mode,'show') && ~isfolder(folder), mkdir(folder); end
assert(isfile(fullfile(here,'hrg_wa81_native.slx')),'请先生成 hrg_wa81_native.slx。');
waves=load81_waveforms(project);
oldpath=path;
restore=onCleanup(@()path(oldpath));
addpath(here,waves.p80);
assert(strcmpi(which('split80_estimate'),fullfile(waves.p80,'split80_estimate.m')));

% 两臂使用同一物理轨迹、端点噪声和传输时延。所有事件位置均为零基。
c=load81_replay(waves,'79',43,7,1);
f=load81_replay(waves,'79',53,7,1);
assert(strcmp(c.kind,'clean') && strcmp(f.kind,'spike') && c.pol==0 && ...
    isequal(c.az,f.az) && f.event==5312 && f.refStrobe(f.event+2)==1);
[~,dc]=legacy(c);
[iso80,df]=legacy(f);
yc=sim81_native(c);
yf=sim81_native(f);
k=(0:numel(f.az)-1)';
extra=k>=2*f.hz & [df,yf(:,13),yf(:,22)]~=0 & [dc,yc(:,13),yc(:,22)]==0;
counts=sum(extra,1);
assert(counts(1)==416,'#80 回放未复现第 53 条第 7 行，请核对输入。');
iso=logical([iso80 yf(:,7)]);
first=[firstframe(iso(:,1) & k>=f.event),firstframe(iso(:,2) & k>=f.event)];
report.latency=struct('extra80',counts(1),'extra81',counts(2),'extra81Published',counts(3), ...
    'firstIso80',first(1),'firstIso81',first(2));

navy=[0.10 0.25 0.42]; orange=[0.81 0.30 0.08]; green=[0.00 0.47 0.42];
fig=canvas('晚到一帧的方向误发',mode);
tl=tiledlayout(fig,3,1,'TileSpacing','compact','Padding','compact');
heading(tl,sprintf('参考晚到一帧  |  静止 %.3f°  ·  相位毛刺 %+.1f mrad',f.angle,f.amp), ...
    '第 79 号场景 53，第 7 行。两组均晚到一帧。只计毛刺组报出方向、干净对照组（场景 43）未报方向的帧。');
rx=f.event+f.delay;
span=[rx-250 rx+4*425];
ax=panel(tl,'区间频差在第 5313 帧到达，采样区间截至第 5312 帧');
stairs(ax,k,c.fRef,'Color',navy,'LineWidth',2);
stairs(ax,k,f.fRef,'--','Color',orange,'LineWidth',1.8);
ylabel(ax,'频差 (mHz)'); xlim(ax,span);
key(ax,{'干净参考','毛刺参考'});
ax=panel(tl,sprintf('有色区域为隔离期    |    首次隔离帧    #80  %d      #81  %d',first));
bands(ax,k,iso,[orange;green],{'#80 固定审核','#81 到达审核'}); xlim(ax,span);
ax=panel(tl,sprintf('自 2 s 起累计新增误发    |    #80  %d 帧      #81 内部 %d 帧，发布 %d 帧',counts));
acc=cumsum(extra);
stairs(ax,k,acc(:,1),'Color',orange,'LineWidth',2.3);
stairs(ax,k,acc(:,3),'Color',green,'LineWidth',2.3);
key(ax,{'#80 MATLAB','#81 Simulink 发布'});
ylim(ax,[-0.04 1.15]*max(counts)); xlim(ax,span);
ylabel(ax,'累计帧数'); xlabel(ax,'零基帧号（1700 帧 / 秒）');
finish(fig,folder,'wa81_latency.png',mode);

% 冻结旧值，分别停发、保持新序号和新时标。下标 5312 是零基 5311 帧。
b=load81_replay(waves,'b1',1,4,0);
cut=5312;
assert(b.pol==0 && b.refStrobe(cut+1)==1);
fake=b; fake.fRef(cut+1:end)=b.fRef(cut);
stop=fake; stop.refStrobe(cut+1:end)=0;
for name={'refSeq','refT0','refT1'}
    stop.(name{1})(cut+1:end)=b.(name{1})(cut);
end
Y=cat(3,sim81_native(b),sim81_native(stop),sim81_native(fake));
t=(0:numel(b.az)-1)'/b.hz;
age=squeeze(Y(:,15,:));
valid=logical(squeeze(Y(:,18,:)));
ang=squeeze(Y(:,5,:));
ang=1e6*(ang-ang(2*b.hz+1,:));
assert(isequal(age(:,1),age(:,3)),'伪新包与干净对照的接收时序应相同。');
report.stale=struct('order',{{'clean','silent','new_stamp_old_value'}}, ...
    'held_mHz',b.fRef(cut),'endAgeFrames',age(end,:),'endAngle_urad',ang(end,:), ...
    'invalidAfterCut',sum(~valid(cut+1:end,:),1));
fig=canvas('断流与旧值重发',mode);
tl=tiledlayout(fig,3,1,'TileSpacing','compact','Padding','compact');
heading(tl,sprintf('参考断流与旧值重发  |  静止 %.3f°  ·  原生 Simulink 回放',b.angle), ...
    sprintf('第 80 号 b1 第 4 行。虚线标出第 %d 帧（%.3f s）。从此断流，或用新序号和新时标重发 %.5f mHz。',cut,cut/b.hz,b.fRef(cut)));
names={'干净参考','断流','新包旧值'};
colors=[navy;green;orange];
ax=panel(tl,'距最近参考测量末端的时间    |    新包旧值与干净参考的年龄曲线重合');
plot(ax,t,age(:,2)/b.hz,'Color',green,'LineWidth',2);
plot(ax,t,age(:,1)/b.hz,'Color',navy,'LineWidth',1.4);
key(ax,{'断流','干净参考与新包旧值'}); ylabel(ax,'参考年龄 (s)');
timeaxis(ax,cut/b.hz); ylim(ax,[-0.2 max(age(end,:))/b.hz*1.08]);
ax=panel(tl,sprintf('内部校正角以 2 s 为零点，含失效期间    |    末值依次为 %+.2f、%+.2f、%+.2f µrad',ang(end,:)));
plot(ax,t,ang(:,1),'Color',navy,'LineWidth',1.6);
plot(ax,t,ang(:,2),'Color',green,'LineWidth',2.5);
plot(ax,t,ang(:,3),'--','Color',orange,'LineWidth',1.8);
key(ax,names); ylabel(ax,'内部角度 (µrad)'); timeaxis(ax,cut/b.hz);
ax=panel(tl,'连续角度有效位    |    有色表示可发布，灰色表示失效。有效位不保证测量值真实。');
bands(ax,t,valid,colors,names); timeaxis(ax,cut/b.hz); xlabel(ax,'时间 (s)');
finish(fig,folder,'wa81_stale.png',mode);
end

function [iso,d]=legacy(s)
[~,~,~,~,~,~,iso,~,~,~,~,~,d]=split80_estimate( ...
    s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,s.cal,true,680,s.zThr,s.dThr);
end

function k=firstframe(mask)
k=find(mask,1)-1;
if isempty(k), k=-1; end
end

function f=canvas(name,mode)
visible='on';
if strcmp(mode,'png'), visible='off'; end
f=figure('Visible',visible,'Name',name,'NumberTitle','off','Color','w', ...
    'Position',[90 80 1160 790],'DefaultAxesFontName','Microsoft YaHei', ...
    'DefaultTextFontName','Microsoft YaHei','DefaultAxesFontSize',10);
end

function heading(tl,main,sub)
title(tl,main,'FontName','Microsoft YaHei','FontSize',16,'FontWeight','bold','Color',[0.08 0.17 0.26]);
subtitle(tl,sub,'FontName','Microsoft YaHei','FontSize',11,'Color',[0.25 0.32 0.36]);
end

function ax=panel(tl,caption)
ax=nexttile(tl); hold(ax,'on'); grid(ax,'on');
set(ax,'Box','off','GridAlpha',0.12,'Color','w','XColor',[.22 .28 .32],'YColor',[.22 .28 .32]);
title(ax,caption,'FontSize',11.5,'Color',[.10 .20 .27]);
end

function key(ax,labels)
legend(ax,labels,'Location','best','Box','on','Color','white','TextColor',[.08 .17 .26],...
    'EdgeColor',[.85 .88 .92],'NumColumns',numel(labels),'AutoUpdate','off');
end

function bands(ax,x,bits,colors,names)
% 用完整帧区间 [k,k+1) 绘制短脉冲，最后一帧也具有宽度。
n=size(bits,2); xx=[x;x(end)+x(2)-x(1)];
for j=1:n
    edges=[1;find(diff(bits(:,j)))+1;numel(xx)];
    for i=1:numel(edges)-1
        color=[.91 .93 .95];
        if bits(edges(i),j), color=colors(j,:); end
        patch(ax,xx(edges([i i+1 i+1 i])),j+[-.31 -.31 .31 .31]',color,'EdgeColor','none');
    end
end
set(ax,'YDir','reverse','YLim',[.5 n+.5],'YTick',1:n,'YTickLabel',names,'YGrid','off');
end

function timeaxis(ax,cut)
xlim(ax,[2 12]); xticks(ax,2:12);
xline(ax,cut,':','Color',[.30 .34 .38],'LineWidth',1.2);
end

function finish(f,folder,name,mode)
if ~strcmp(mode,'show')
    exportgraphics(f,fullfile(folder,name),'Resolution',160,'BackgroundColor','white');
end
if strcmp(mode,'png'), close(f); drawnow; end
end
