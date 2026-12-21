function report=analyze85(cache,dest)
% 载波仿真指标。硬件见证量只供离线判定。先从0冷起振，再在整段末端估计斜率。
% 运动率统一取 rad/s；零角 PSD 与 Allan 使用末1.5秒实测解调角增量，不接入控制。
if nargin<2,dest=fileparts(mfilename('fullpath'));end
if ~isfolder(dest),mkdir(dest);end
fs=1700;
report=struct('release',version('-release'),'frameRate',fs,'carriersPerFrame',4,'runs',36,'ticks',0);
fig=figure('Visible','off','Color','w','Position',[100 100 1360 810]);endFig=onCleanup(@()close(fig));
tiledlayout(2,2,'TileSpacing','compact');names={'Continuous','TDM separate','TDM shared'};
for i=1:4,ax(i)=nexttile;hold(ax(i),'on');grid(ax(i),'on');end
for m=1:3
    for j=1:12
        d=load(fullfile(cache,sprintf('m%d_case%02d.mat',m,j)));p=d.p;r=d.r;
        assert(d.mode==m && d.j==j && p.E0==0 && all(isfinite(r.az)));
        report.parallel=d.report; report.ticks=report.ticks+p.frames*p.frame;
        A=sqrt(r.x.^2+r.y.^2+r.vx.^2+r.vy.^2);
        M=sqrt(r.E);tail=r.t>r.t(end)-.1;
        bad=find(abs(A-1)>.05,1,'last');if isempty(bad),bad=0;end
        if bad+1>p.frames-85,settled=NaN;else,settled=(bad+1)/fs;end
        row=struct('mode',m,'run',j,'Cc_pF',p.cc*1e12,'arm',p.arm,'rate_urad_s',1e6*p.omega,...
            'frames',p.frames,'startup_ms',1000*settled,'overshoot_pct',max(0,100*(max(A)-1)),...
            'tailRipple_pct',100*(max(A(tail))-min(A(tail))),'finalA',A(end),'finalObserved',M(end),...
            'clips',sum(r.clips),'postClips',sum(r.clips(tail)),'PRLfinal_rad',r.lead(end),...
            'lastTemp_C',r.temp(end),'S3final',r.s3(end),'feed_A',mean(r.feed_A(tail)),...
            'sideX_V',sqrt(mean(r.upperX(tail).^2)),'sideY_V',sqrt(mean(r.upperY(tail).^2)));
        rows(12*(m-1)+j)=row; %#ok<AGROW>
        if j==9
            plot(ax(1),r.t*1000,A,'LineWidth',1.6,'DisplayName',names{m});
        elseif j>=10
            a=-unwrap(r.az)/(4*p.B);
            % 每帧同相位采样的机械张量给出独立见证，绝不馈入读出。
            mech=-unwrap(atan2(2*(r.x.*r.y+r.vx.*r.vy),r.x.^2+r.vx.^2-r.y.^2-r.vy.^2))/(4*p.B);
            fit=r.t>1;
            x=polyfit(r.t(fit),a(fit),1);rate(j-9)=1e6*x(1); %#ok<AGROW>
            x=polyfit(r.t(fit),mech(fit),1);physical(j-9)=1e6*x(1); %#ok<AGROW>
            if j==11
                k=find(r.t>=.5);v=diff(a(k))*fs;
                [freq,density]=waNoisePSD(v,fs,512);[tau,av,adev,pairs]=waAllanVar(v,fs,2.^(0:8));
                psd=table(freq,density,'VariableNames',{'Hz','rad2_s2_per_Hz'});
                allan=table(tau,av,adev,pairs,'VariableNames',{'tau_s','var_rad2_s2','adev_rad_s','pairs'});
                writetable(psd,fullfile(dest,sprintf('PSD85_mode%d.csv',m)));
                writetable(allan,fullfile(dest,sprintf('Allan85_mode%d.csv',m)));
                loglog(ax(3),freq(2:end),density(2:end),'DisplayName',names{m});
                loglog(ax(4),tau,adev*1e6,'o-','LineWidth',1.3,'DisplayName',names{m});
                noise(m)=struct('mode',m,'samples',numel(v),'meanRate_urad_s',mean(v)*1e6,...
                    'minAdev_urad_s',min(adev)*1e6,'lastPairs',pairs(end),'tauMax_s',tau(end)); %#ok<AGROW>
                trace=table(r.t,r.ix,r.iy,r.qx,r.qy,r.az,r.s3,r.phi2,r.E,r.lead,r.clips,r.temp,...
                    'VariableNames',{'s','Ix','Iy','Qx','Qy','az4_rad','S3','phi2_rad','E','lead_rad','clips','temp_C'});
                writetable(trace,fullfile(dest,sprintf('still85_mode%d.csv',m)));
            end
        end
    end
    gap=rate-rate(2);gain=(rate(3)-rate(1))/20;
    plot(ax(2),[-10 0 10],gap,'o-','LineWidth',1.6,'DisplayName',names{m});
    stats(m)=struct('mode',m,'rates_urad_s',rate,'rawReversed',nnz(rate.*[-1 0 1]<0),...
        'differentialScale',gain,'scaleError_pct',100*abs(gain-1),'zeroSubtracted_urad_s',gap,...
        'physical_urad_s',physical,'physicalScale',(physical(3)-physical(1))/20); %#ok<AGROW>
end
T=struct2table(rows);writetable(T,fullfile(dest,'carrier85_cases.csv'));
report.response=stats;report.noise=noise;report.nominal=carrier85_params();
good=T.arm==2 & T.run<=9;
report.maxStart_ms=max(T.startup_ms(good));report.maxOvershoot_pct=max(T.overshoot_pct(good));
report.maxRipple_pct=max(T.tailRipple_pct(good));report.clipTotal=sum(T.clips(good));
report.startOK=all(T.startup_ms(good)<300 & T.overshoot_pct(good)<5 & T.tailRipple_pct(good)<5);
report.scaleOK=all([stats.scaleError_pct]<1);
report.muxRelativeZero_mrad_s=(stats(3).rates_urad_s(2)-stats(2).rates_urad_s(2))/1e3;
report.muxAbsoluteZero_mrad_s=stats(3).rates_urad_s(2)/1e3;
report.zeroGateOK=abs(report.muxAbsoluteZero_mrad_s)<.01;
f=fopen(fullfile(dest,'carrier85.json'),'w','n','UTF-8');assert(f>=0);fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
title(ax(1),'Cold start   |   2 pF, compensated');xlabel(ax(1),'Time (ms)');ylabel(ax(1),'Mechanical amplitude');
yline(ax(1),.95,':','HandleVisibility','off');xline(ax(1),300,':','HandleVisibility','off');
title(ax(2),'Differential response   |   zero subtracted offline');xlabel(ax(2),'Input (urad/s)');ylabel(ax(2),'Measured (urad/s)');
title(ax(3),'Welch PSD   |   static input, 1.5 s');xlabel(ax(3),'Frequency (Hz)');ylabel(ax(3),'Rate PSD ((rad/s)^2/Hz)');
title(ax(4),'Overlapping Allan deviation   |   short record');xlabel(ax(4),'Averaging time (s)');ylabel(ax(4),'Deviation (urad/s)');
for i=1:4
    if i>2,set(ax(i),'XScale','log','YScale','log');end
    legend(ax(i),'Location','best');set(ax(i),'FontSize',11);
end
exportgraphics(fig,fullfile(dest,'carrier85.png'),'Resolution',150);
disp(struct2table(stats));disp(T(good,1:9));
end
