function res=verify97_hot(dest,cache)
% 轨道 P0-2：高温 (+85 C) 双速 AP(1/16)/EQ(1/2) 协同限率与跨方位、跨种子、双 Q 连续性及全三速验证。
% 1) hot97_ablation.csv：固定 g1 +85 C 双 Q 对比 #96 慢速 EQ(4096) vs AP-only(arm=1) vs #97 双速协同(32768)；
% 2) hot97_continuity.csv：4 方位 (5.625/28.125/53.4375/84.375 deg) x 3 独立随机种子 x 双 Q (30k/24k) = 24 次 6 s 连续性矩阵；
% 3) hot97_triplets.csv：u=50/100 x Q=30k/24k +85 C 全三速组（4 组 12 次 6 s 闭环，检验 10 Hz 拍频消除与 good=3400/3400）。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,cache=fullfile(tempdir,'wa97_cache');end
if ~isfolder(cache),mkdir(cache);end

tmpDir=fullfile(tempdir,'wa97_slprj_hot');
if ~isfolder(tmpDir),mkdir(tmpDir);end
Simulink.fileGenControl('set','CacheFolder',tmpDir,'CodeGenFolder',tmpDir);

m='WA97_Nav_N200'; load_system(m); clM=onCleanup(@()close_system(m,0));
savedTraces={};

% === Part 1: 受控消融（#96 slow EQ vs AP-only vs #97 dual-rate AP+EQ）===
ablRows={};
ablCfgs={ ...
    3, 4096,  'WA96_SlowEQ_4096'; ...
    1, 4096,  'AP_Only_NoEQHold'; ...
    3, 32768, 'WA97_DualRate_32768'};
for ci=1:size(ablCfgs,1)
    [arm,eqStep,lbl]=ablCfgs{ci,:};
    for Q=[30000 24000]
        nm=sprintf('H97_abl_%s_Q%d',lbl,Q);
        cf=fullfile(cache,[nm '.mat']);
        [p,b]=case93(200,50,1,0);
        p.Q=Q; p.tempC=85; p.tempRate=0; b.rate=0; p.frames=10200;
        if isfile(cf)
            x=load(cf);
        else
            in=input97(m,p,b,arm,3,0,eqStep);
            x=capture97(sim(in),p,b);
            save(cf,'-struct','x');
        end
        av=x.angleValid>0; i1=find(av,1,'first');
        lost=nnz(av(i1:end)==0);
        I=x.r.t>5 & x.r.t<=6;
        eA=1e6*(x.mp.fitA(I)/p.pa-1); eB=1e6*(x.mp.fitB(I)/p.pb-1);
        ablRows{end+1}=struct('config',string(lbl),'arm',arm,'eqStepQ16',eqStep,'Q',Q,...
            'firstLock_s',round((i1-1)/1700,3),'epoch',max(x.epoch),'lostAfterFirst',lost,...
            'validTail',nnz(av(I)),'thermalOK',nnz(x.r.thermalOK),'flsTail',nnz(x.motion(I)),...
            'maxPolePPM',round(max(abs([eA;eB])),2),'satTotal',sum(x.fixedSatTotal)); %#ok<AGROW>
        fprintf('HotAbl %-20s Q=%5d | first=%.3fs epoch=%d lost=%-3d maxPPM=%.1f sat=%d\n',...
            lbl,Q,(i1-1)/1700,max(x.epoch),lost,max(abs([eA;eB])),sum(x.fixedSatTotal));
    end
end
Tabl=struct2table([ablRows{:}]);
writetable(Tabl,fullfile(dest,'hot97_ablation.csv'));

% === Part 2: 跨方位 (4) x 跨随机种子 (3) x 双 Q (2) = 24 次 6 s 连续性压力矩阵 ===
azList=[5.625 28.125 53.4375 84.375];
seedList=[97101 97102 97103];
contRows={};
for Q=[30000 24000]
    for ai=1:numel(azList)
        for si=1:numel(seedList)
            az=azList(ai); sd=seedList(si);
            nm=sprintf('H97_cont_Q%d_az%d_s%d',Q,round(az*1000),sd);
            cf=fullfile(cache,[nm '.mat']);
            [p,b]=case93(200,50,1,0);
            p.Q=Q; p.tempC=85; p.tempRate=0; p.betaDeg=az; p.seedOffset=sd;
            b.rate=0; b.beta=az; b.seed=sd; p.frames=10200;
            if isfile(cf)
                x=load(cf);
            else
                in=input97(m,p,b,3,3,0,32768);
                x=capture97(sim(in),p,b);
                save(cf,'-struct','x');
            end
            av=x.angleValid>0; i1=find(av,1,'first');
            lost=nnz(av(i1:end)==0);
            I=x.r.t>5 & x.r.t<=6;
            eA=1e6*(x.mp.fitA(I)/p.pa-1); eB=1e6*(x.mp.fitB(I)/p.pb-1);
            rate0=ols_rate(x.angle_corr,x.r.t,I);
            contRows{end+1}=struct('Q',Q,'betaDeg',az,'seed',sd,'firstLock_s',round((i1-1)/1700,3),...
                'epoch',max(x.epoch),'lostAfterFirst',lost,'validTail',nnz(av(I)),...
                'zeroTail',round(rate0,4),'flsTail',nnz(x.motion(I)),...
                'stdR80_uradS',round(std(x.rate80(I))*1e3,2),'maxPolePPM',round(max(abs([eA;eB])),2),...
                'alarm',nnz(x.mp.delayAlarm),'clips',sum(x.r.clips),'satTotal',sum(x.fixedSatTotal)); %#ok<AGROW>
        end
    end
end
Tcont=struct2table([contRows{:}]);
writetable(Tcont,fullfile(dest,'hot97_continuity.csv'));
fprintf('HotCont 24-run summary: maxEpoch=%d, totalLost=%d, maxFls=%d, maxPolePPM=%.2f, totalSat=%d\n',...
    max(Tcont.epoch),sum(Tcont.lostAfterFirst),sum(Tcont.flsTail),max(Tcont.maxPolePPM),sum(Tcont.satTotal));

% === Part 3: +85 C 全三速 H 组验证 (u=50/100 x Q=30k/24k) ===
tripRows={};
for u=[50 100]
    for Q=[30000 24000]
        rates=zeros(3,1); valids=zeros(3,1); goods=zeros(3,1); revs=zeros(3,1); flss=zeros(3,1);
        epochs=zeros(3,1); losts=zeros(3,1); pMax=zeros(3,1); pRms=zeros(3,1);
        stdR80=zeros(3,1); beat10=zeros(3,1); zTrips=zeros(3,1);
        alarms=zeros(3,1); clips=zeros(3,1); sats=zeros(3,1); pks=zeros(3,1);
        for rIdx=1:3
            j=rIdx-2;
            nm=sprintf('H97_trip_u%d_Q%d_j%d',u,Q,j);
            cf=fullfile(cache,[nm '.mat']);
            [p,b]=case93(200,u,1,j);
            p.Q=Q; p.tempC=85; p.tempRate=0; b.rate=0; p.frames=10200;
            if isfile(cf)
                x=load(cf);
            else
                in=input97(m,p,b,3,3,0,32768);
                x=capture97(sim(in),p,b);
                save(cf,'-struct','x');
            end
            if u==50 && j==0
                savedTraces{end+1}=x; %#ok<AGROW>
            end
            t=x.r.t; I=t>5 & t<=6;
            av=x.angleValid>0; i1=find(av,1,'first');
            losts(rIdx)=nnz(av(i1:end)==0);
            epochs(rIdx)=max(x.epoch);
            rates(rIdx)=ols_rate(x.angle_corr,t,I);
            valids(rIdx)=nnz(av(I));
            goods(rIdx)=nnz(x.motion(I)==j & j~=0);
            revs(rIdx)=nnz(x.motion(I)*j<0);
            flss(rIdx)=nnz(x.motion(I)~=0 & j==0);
            eA=1e6*(x.mp.fitA(I)/p.pa-1); eB=1e6*(x.mp.fitB(I)/p.pb-1);
            pRms(rIdx)=rms([eA;eB]); pMax(rIdx)=max(abs([eA;eB]));
            stdR80(rIdx)=std(x.rate80(I))*1e3;
            zTrips(rIdx)=nnz(abs(x.rate80(I)-x.rate480(I))>0.08485160462989885);
            % Measure exact 10 Hz bin amplitude in angle_corr residual (urad)
            zD=(x.angle_corr(I)-x.angle_corr(find(I,1))-rates(rIdx)*1e-6*(t(I)-t(find(I,1))))*1e6;
            F=abs(fft(zD))*2/numel(zD);
            beat10(rIdx)=F(11); % bin 11 = 10 Hz (1 s window)
            alarms(rIdx)=nnz(x.mp.delayAlarm(I)); clips(rIdx)=sum(x.r.clips);
            sats(rIdx)=sum(x.fixedSatTotal); pks(rIdx)=max(x.fixedPeakWord);
        end
        zero=rates(2); scalePct=5*(rates(3)-rates(1))-100;
        stable=abs(zero)<=2 && abs(scalePct)<=2 && sum(valids)==5100 && max(epochs)==1 && sum(losts)==0 && ~any(clips+alarms) && sum(sats)==0;
        strict=stable && sum(goods)==3400 && ~any(flss+revs) && max(pMax)<50;
        tripRows{end+1}=struct('unit',u,'Q',Q,'zero',round(zero,4),'scalePct',round(scalePct,4),...
            'valid',sum(valids),'epoch',max(epochs),'lostAfterFirst',sum(losts),...
            'good',sum(goods),'rev',sum(revs),'fls',sum(flss),...
            'stdR80Max',round(max(stdR80),2),'beat10Hz_uRad',round(max(beat10),4),'zTrips',sum(zTrips),...
            'poleRMS',round(rms(pRms),2),'maxPolePPM',round(max(pMax),2),...
            'alarm',sum(alarms),'clips',sum(clips),'satTotal',sum(sats),'peakWord',max(pks),'strict',double(strict)); %#ok<AGROW>
        fprintf('HotTrip u=%3d Q=%5d | zero=%+.4f scale=%+.3f%% epoch=%d lost=%d good=%d/3400 fls=%d beat10=%.3f maxPPM=%.1f strict=%d\n',...
            u,Q,zero,scalePct,max(epochs),sum(losts),sum(goods),sum(flss),max(beat10),max(pMax),strict);
    end
end
clear clM;
Ttrip=struct2table([tripRows{:}]);
writetable(Ttrip,fullfile(dest,'hot97_triplets.csv'));
res=struct('ablation',Tabl,'continuity',Tcont,'triplets',Ttrip,'traces',{savedTraces});
end

function v=ols_rate(a,t,I)
w=t(I)-mean(t(I)); z=a(I); v=1e6*(w'*(z-z(1)))/(w'*w);
end
