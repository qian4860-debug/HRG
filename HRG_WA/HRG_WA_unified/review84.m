function report=review84(draw)
% 快速复核磁盘上的第84号证据和计分口径。无需大波形。完整重算见第84号说明。
% 默认不画图。review84(true) 由回放明细重画两个共模通道状态的弱区可辨识性。
if nargin<1,draw=false;end
folder=fullfile(fileparts(mfilename('fullpath')),'tests');
loadEvidence=@(name)jsondecode(fileread(fullfile(folder,[name '.json'])));
a=loadEvidence('anchor84');r=loadEvidence('rx84');b=loadEvidence('budget84');
native=loadEvidence('native84');obs=loadEvidence('observer84');audit=loadEvidence('strict84');
v=loadEvidence('summary84');h=v.holdout;f=h.v84;t=h.v83_tight;
x=loadEvidence('extra84');legacy=loadEvidence('legacy84');stress=loadEvidence('stress84');
assert(a.passed && a.resumeChecks==8 && sum([a.persistent.badPackets])==2160);
assert(all([a.persistent.badPermitted]==0 & [a.persistent.firstCleanBlocked]==0));
assert(a.persistent(1).secondBlocked==216 && r.maxAbs==0);
assert(audit.count==17 && audit.forbidden+audit.matrix_gains+audit.non_scalar==0);
assert(native.frames==598400 && native.outputs==31 && native.maxError<1e-7);
for i=1:numel(native.exact),assert(native.errors.(native.exact{i})==0);end
assert(obs.frames==81600 && all([obs.cases.angleError_rad]<1e-9));
assert(all(vertcat(obs.cases.error)==0,'all'));
assert(f.weakRight==240 && h.noCommon.weakReject==240 && f.allRight==480);
assert(f.pulse.strongTailRight==48 && h.noInertia.pulse.strongTailReject==48);
assert(t.rev19125==745 && f.motionReverse==0 && f.unrecoveredTracks==0 && f.outside==0);
assert(f.staticBad<=.15*t.staticBad && f.staticFrames==t.staticFrames);
assert(legacy.v84.h79_27.total==1296 && legacy.v84.meetsExtraLimit && legacy.v84.meetsSmokeCoverage);
assert(stress.nominal.counter.right==16 && stress.nominal.blind.right==288);
assert(x.all.physical.right+x.all.physical.untriggered==x.all.physical.n);
assert(all([b.sweep.total]==[b.sweep.right]+[b.sweep.wrong]+[b.sweep.overlap]+[b.sweep.residual]));
% 复核分母。afterStop 实际覆盖运动轨内全部零速帧，含起动前。
arms={'v83_tight','noBlank','oneWindow','v84'};
for i=1:numel(arms)
    d=h.(arms{i});
    report(i)=struct('arm',string(arms{i}),'static',d.staticBad,'mixedZero',d.afterStop,...
        'allZero',d.staticBad+d.afterStop,'zeroFrames',17000*d.tracks-d.slowFrames,...
        'reverse',d.motionReverse,'correctPct',100*d.correctMotionFraction,...
        'anglePct',100*d.postAngleFraction); %#ok<AGROW>
end
report=struct2table(report);disp(report);
if ~draw,return;end
T=readtable(fullfile(folder,'stress84_tracks.csv'),'TextType','string');
fig=figure('Visible','off','Color','w','Position',[40 40 1100 525]);
done=onCleanup(@()close(fig)); %#ok<NASGU>
g=tiledlayout(fig,1,2,'TileSpacing','compact','Padding','compact');
modes=["nominal" "stuckValid"];labels=["独立鉴频器正常" "读数冻结，时标仍更新"];
colors=[.02 .38 .52;.81 .36 .08;.47 .21 .63];markers={'o','+','x'};
for k=1:2
    ax=nexttile(g);hold(ax,'on');grid(ax,'on');axis(ax,[-1.65 1.65 -1.65 1.65]);axis(ax,'square');
    plot(ax,[-1.65 1.65],[-1.65 1.65],'--','Color',[.5 .55 .59],'HandleVisibility','off');
    yline(ax,0,'--','Color',[.5 .55 .59],'HandleVisibility','off');
    tags=["pulse" "phase" "common"];
    for j=1:3
        w=T(T.source=="blind84" & T.delay==20 & T.sensor==modes(k) & T.kind==tags(j) & T.weak1==1,:);
        assert(height(w)==6 && all(w.weak2 & w.weak3 & w.weak4));
        ref=[w.deltaRef1;w.deltaRef2;w.deltaRef3;w.deltaRef4];
        z=[w.evidence1;w.evidence2;w.evidence3;w.evidence4];
        scatter(ax,ref,z,44,colors(j,:),markers{j},'LineWidth',1.4);
    end
    set(ax,'FontName','Microsoft YaHei','FontSize',11);
    title(ax,labels(k));xlabel(ax,'相邻参考报文差  j  (mHz)');
    ylabel(ax,'弱区校正证据  z_P  (mHz)');
    if k==1,legend(ax,{'真实频差脉冲','参考相位异常','参考异常叠加共模'},'Location','northwest','Box','off');end
end
title(g,'弱观测区  |  每图 72 个边沿，报文延迟 20 帧','FontName','Microsoft YaHei','FontSize',15);
exportgraphics(fig,fullfile(folder,'weak84.png'),'Resolution',145);
end
