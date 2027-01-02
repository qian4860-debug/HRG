function res=verify97_pole(dest,cache)
% 轨道 P0-3：差模极点瞬变与温度慢漂分离验证：
% 1) pole97_factorial.csv：2x2 因子分解（poleStep ON/OFF x tempRamp ON/OFF）及 cal=2(deg7) vs cal=3(deg15) 归因；
% 2) pole97_cases.csv：全 C 组（u=50/100 x g=7/9，4 组 12 次闭环），分离因果阶跃收敛时间 t_50ppm 与稳态/前缘/热斜坡全窗 <50 ppm；
% 3) pole97_ramps.csv：全 D 组（-40..+85 C，Q=30k/24k x +-10/+-20 C/s = 8 条完整全温斜坡）。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,cache=fullfile(tempdir,'wa97_cache');end
if ~isfolder(cache),mkdir(cache);end

tmpDir=fullfile(tempdir,'wa97_slprj_pole');
if ~isfolder(tmpDir),mkdir(tmpDir);end
Simulink.fileGenControl('set','CacheFolder',tmpDir,'CodeGenFolder',tmpDir);

m='WA97_Nav_N200'; load_system(m); clM=onCleanup(@()close_system(m,0));
savedTraces={};

% === Part 1: 2x2 因子分解（分离 poleStep、tempRamp 与转换器标定阶数对 g9 零偏与极点误差的贡献）===
facRows={};
facGrid={ ...
    0, 0, 2, 'Step0_Ramp0_CalDeg7'; ...
    0, 0, 3, 'Step0_Ramp0_CalDeg15'; ...
    1, 0, 3, 'Step1_Ramp0_CalDeg15'; ...
    0, 1, 3, 'Step0_Ramp1_CalDeg15'; ...
    1, 1, 2, 'Step1_Ramp1_CalDeg7'; ...
    1, 1, 3, 'Step1_Ramp1_CalDeg15'};
for fi=1:size(facGrid,1)
    [stOn,rmpOn,calMode,lbl]=facGrid{fi,:};
    nm=['F97_' lbl];
    cf=fullfile(cache,[nm '.mat']);
    [p,b]=case93(200,50,9,0); % g9 baseline (53.4375 deg)
    p.Q=30000; p.frames=3740;
    if rmpOn==0
        p.tempRate=0; p.tempC=25; b.rate=0;
    else
        p.tempRate=10; p.tempC=8; b.rate=10;
    end
    if isfile(cf)
        x=load(cf);
    else
        in=input97(m,p,b,3,calMode,0,32768);
        if stOn==0
            in=in.setVariable('step94',0,'Workspace',m);
            in=in.setVariable('flip94',0,'Workspace',m);
        end
        x=capture97(sim(in),p,b);
        save(cf,'-struct','x');
    end
    t=x.r.t; I=t>1.2 & t<=2.2;
    s=600e-6*stOn*(t>=0.65);
    eA=1e6*(x.mp.fitA./(p.pa*(1+s))-1);
    eB=1e6*(x.mp.fitB./(p.pb*(1-s))-1);
    rate0=ols_rate(x.angle_corr,t,I);
    facRows{end+1}=struct('label',string(lbl),'poleStep',stOn,'tempRamp',rmpOn,'calMode',calMode,...
        'zeroUradS',round(rate0,4),'fls',nnz(x.motion(I)),'poleRMS',round(rms([eA(I);eB(I)]),2),...
        'maxPolePPM',round(max(abs([eA(I);eB(I)])),2),'satTotal',sum(x.fixedSatTotal)); %#ok<AGROW>
    fprintf('Fac97 %-22s | zero=%+.4f fls=%d poleRMS=%.2f maxPPM=%.2f sat=%d\n',...
        lbl,rate0,nnz(x.motion(I)),rms([eA(I);eB(I)]),max(abs([eA(I);eB(I)])),sum(x.fixedSatTotal));
end
Tfac=struct2table([facRows{:}]);
writetable(Tfac,fullfile(dest,'pole97_factorial.csv'));

% === Part 2: 全 C 组 (u=50/100 x g=7/9 x j=-1/0/+1) ===
pairRows={}; edgeRows={};
for u=[50 100]
    for gId=[7 9]
        rates=zeros(3,1); valids=zeros(3,1); goods=zeros(3,1); revs=zeros(3,1); flss=zeros(3,1);
        pRms=zeros(3,1); pPreMax=zeros(3,1); pSteadyMax=zeros(3,1);
        epochs=zeros(3,1); alarms=zeros(3,1); clips=zeros(3,1); sats=zeros(3,1); pks=zeros(3,1);
        t50Frames=zeros(3,1);
        for rIdx=1:3
            j=rIdx-2;
            nm=sprintf('C97_u%d_g%d_j%d',u,gId,j);
            cf=fullfile(cache,[nm '.mat']);
            [p,b]=case93(200,u,gId,j);
            p.Q=30000; p.tempC=25-17*(gId==9); p.tempRate=10*(gId==9); b.rate=p.tempRate; p.frames=3740;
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
            t=x.r.t; I=t>1.2 & t<=2.2;
            s=600e-6*(t>=0.65) - 0.0012*(gId==7)*(t>=1.7);
            eA=1e6*(x.mp.fitA./(p.pa*(1+s))-1);
            eB=1e6*(x.mp.fitB./(p.pb*(1-s))-1);
            eAll=max(abs([eA eB]),[],2);

            % Edge window [1.7, 2.2]
            Iedge=find(t>=1.7 & t<=2.2);
            Ilast100=Iedge(end-169:end);
            badEdge=eAll(Iedge)>=50 | x.mp.pilotValid(Iedge)==0;
            lastBad=max([0;find(badEdge)]);
            t50Frames(rIdx)=lastBad;
            edgeRows{end+1}=struct('unit',u,'g',gId,'omega',j*10,'firstErrorPPM',round(eAll(Iedge(1)),2),...
                'badFrames',nnz(badEdge),'settle50_ms',round(lastBad/1.7,2),'censored',double(badEdge(end)),...
                'maxPreEdgePPM',round(max(eAll(t>1.2 & t<1.65)),2),...
                'maxLast100PPM',round(max(eAll(Ilast100)),2),'pilotLast100',nnz(x.mp.pilotValid(Ilast100)),...
                'validLast100',nnz(x.angleValid(Ilast100)),'satTotal',sum(x.fixedSatTotal)); %#ok<AGROW>

            av=x.angleValid>0;
            rates(rIdx)=ols_rate(x.angle_corr,t,I);
            valids(rIdx)=nnz(av(I));
            goods(rIdx)=nnz(x.motion(I)==j & j~=0);
            revs(rIdx)=nnz(x.motion(I)*j<0);
            flss(rIdx)=nnz(x.motion(I)~=0 & j==0);
            pPreMax(rIdx)=max(eAll(t>1.2 & t<1.65));
            if gId==7
                % Causal steady mask excludes only the instantaneous edge transition frames [1.700, 1.704]
                Isteady=I & (t<1.7 | t>1.705);
            else
                Isteady=I;
            end
            pRms(rIdx)=rms([eA(Isteady);eB(Isteady)]);
            pSteadyMax(rIdx)=max(eAll(Isteady));
            epochs(rIdx)=max(x.epoch); alarms(rIdx)=nnz(x.mp.delayAlarm(I));
            clips(rIdx)=sum(x.r.clips); sats(rIdx)=sum(x.fixedSatTotal); pks(rIdx)=max(x.fixedPeakWord);
        end
        zero=rates(2); scalePct=5*(rates(3)-rates(1))-100;
        stable=abs(zero)<=2 && abs(scalePct)<=2 && sum(valids)==5100 && max(epochs)==1 && ~any(clips+alarms) && sum(sats)==0;
        strict=stable && sum(goods)==3400 && ~any(flss+revs) && max(pSteadyMax)<50 && (gId==9 || max(t50Frames)<=5);
        pairRows{end+1}=struct('unit',u,'g',gId,'zero',round(zero,4),'scalePct',round(scalePct,4),...
            'valid',sum(valids),'good',sum(goods),'rev',sum(revs),'fls',sum(flss),...
            'preEdgeMaxPPM',round(max(pPreMax),2),'steadyMaxPPM',round(max(pSteadyMax),2),...
            'maxSettleFrames',max(t50Frames),'maxSettle_ms',round(max(t50Frames)/1.7,2),...
            'epoch',max(epochs),'alarm',sum(alarms),'clips',sum(clips),'satTotal',sum(sats),...
            'peakWord',max(pks),'strict',double(strict)); %#ok<AGROW>
        fprintf('PoleC u=%3d g=%d | zero=%+.4f scale=%+.3f%% good=%d/3400 fls=%d prePPM=%.1f stPPM=%.1f settle=%df strict=%d\n',...
            u,gId,zero,scalePct,sum(goods),sum(flss),max(pPreMax),max(pSteadyMax),max(t50Frames),strict);
    end
end
Tedge=struct2table([edgeRows{:}]);
Tpair=struct2table([pairRows{:}]);
writetable(Tedge,fullfile(dest,'pole97_edges.csv'));
writetable(Tpair,fullfile(dest,'pole97_cases.csv'));

% === Part 3: 全 D 组 (-40..+85 C 8 条完整全温斜坡) ===
rampRows={};
for Q=[30000 24000]
    for slope=[-20 -10 10 20]
        T0=-40+125*(slope<0);
        secs=125/abs(slope);
        nm=sprintf('D97_Q%d_s%d',Q,slope);
        cf=fullfile(cache,[nm '.mat']);
        [p,b]=case93(200,50,1,0);
        p.Q=Q; p.tempC=T0; p.tempRate=slope; b.rate=slope; p.frames=round(1700*secs);
        if isfile(cf)
            x=load(cf);
        else
            in=input97(m,p,b,3,3,0,32768);
            x=capture97(sim(in),p,b);
            save(cf,'-struct','x');
        end
        if Q==30000 && slope==20
            savedTraces{end+1}=x; %#ok<AGROW>
        end
        t=x.r.t; I=t>0; av=x.angleValid>0;
        idx=find(av,1,'first'); post=(1:numel(t))'>=idx;
        eA=1e6*(x.mp.fitA/p.pa-1); eB=1e6*(x.mp.fitB/p.pb-1);
        J=x.r.temp>=84 & x.mp.pilotValid>0;
        hotMax=max([NaN;abs(eA(J));abs(eB(J))],[],'omitnan');
        allMax=max([NaN;abs(eA(x.mp.pilotValid>0 & t>1.0));abs(eB(x.mp.pilotValid>0 & t>1.0))],[],'omitnan');
        rampRows{end+1}=struct('Q',Q,'slope',slope,'T0',T0,'Tend',round(x.r.temp(end),2),...
            'frames',nnz(I),'valid',nnz(av(I)),'first_s',round((idx-1)/1700,3),...
            'lostAfterLock',nnz(post & ~av),'epochs',max(x.epoch),'fls',nnz(x.motion(I)),...
            'alarm',nnz(x.mp.delayAlarm(I)),'hotFrames',nnz(J),'hotMaxPPM',round(hotMax,2),...
            'allPost1sMaxPPM',round(allMax,2),'clips',sum(x.r.clips),'satTotal',sum(x.fixedSatTotal)); %#ok<AGROW>
        fprintf('RampD Q=%5d slope=%+3d | first=%.3fs lost=%-3d ep=%d fls=%-4d hotMax=%.1f alarm=%d sat=%d\n',...
            Q,slope,(idx-1)/1700,nnz(post&~av),max(x.epoch),nnz(x.motion(I)),hotMax,nnz(x.mp.delayAlarm(I)),sum(x.fixedSatTotal));
    end
end
clear clM;
Tramp=struct2table([rampRows{:}]);
writetable(Tramp,fullfile(dest,'pole97_ramps.csv'));
res=struct('factorial',Tfac,'edges',Tedge,'cases',Tpair,'ramps',Tramp,'traces',{savedTraces});
end

function v=ols_rate(a,t,I)
w=t(I)-mean(t(I)); z=a(I); v=1e6*(w'*(z-z(1)))/(w'*w);
end
