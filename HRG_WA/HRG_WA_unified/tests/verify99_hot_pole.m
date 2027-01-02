function res=verify99_hot_pole(dest,cache)
% #99 轨道 C：WA99_Nav_N200 高温三速 (H 4组)、极点阶跃/慢漂 (C 4组) 与 -40..+85 C 全温斜坡 (D 8条，验证 8/8 零误报)。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,cache=fullfile(tempdir,'wa99_cache');end
if ~isfolder(cache),mkdir(cache);end

tmpDir=fullfile(tempdir,'wa99_slprj_hp');
if ~isfolder(tmpDir),mkdir(tmpDir);end
Simulink.fileGenControl('set','CacheFolder',tmpDir,'CodeGenFolder',tmpDir);

m='WA99_Nav_N200'; load_system(m); clM=onCleanup(@()close_system(m,0));
savedTraces={};

% === 1) +85 C 全三速 H 组 ===
hRows={};
for u=[50 100]
    for Q=[30000 24000]
        rates=zeros(3,1); valids=zeros(3,1); goods=zeros(3,1); revs=zeros(3,1); flss=zeros(3,1);
        epochs=zeros(3,1); losts=zeros(3,1); pMax=zeros(3,1); pRms=zeros(3,1);
        alarms=zeros(3,1); clips=zeros(3,1); sats=zeros(3,1); pks=zeros(3,1);
        for rIdx=1:3
            j=rIdx-2;
            nm=sprintf('H99_u%d_Q%d_j%d',u,Q,j);
            cf=fullfile(cache,[nm '.mat']);
            [p,b]=case93(200,u,1,j);
            p.Q=Q; p.tempC=85; p.tempRate=0; b.rate=0; p.frames=10200;
            if isfile(cf)
                x=load(cf);
            else
                in=input99(m,p,b,3,3,0,32768,98010);
                x=capture97(sim(in),p,b);
                save(cf,'-struct','x');
            end
            if u==50 && j==0, savedTraces{end+1}=x; end %#ok<AGROW>
            t=x.r.t; I=t>5 & t<=6; av=x.angleValid>0; i1=find(av,1,'first');
            losts(rIdx)=nnz(av(i1:end)==0); epochs(rIdx)=max(x.epoch);
            rates(rIdx)=ols_rate(x.angle_corr,t,I); valids(rIdx)=nnz(av(I));
            goods(rIdx)=nnz(x.motion(I)==j & j~=0); revs(rIdx)=nnz(x.motion(I)*j<0);
            flss(rIdx)=nnz(x.motion(I)~=0 & j==0);
            eA=1e6*(x.mp.fitA(I)/p.pa-1); eB=1e6*(x.mp.fitB(I)/p.pb-1);
            pRms(rIdx)=rms([eA;eB]); pMax(rIdx)=max(abs([eA;eB]));
            alarms(rIdx)=nnz(x.mp.delayAlarm(I)); clips(rIdx)=sum(x.r.clips);
            sats(rIdx)=sum(x.fixedSatTotal); pks(rIdx)=max(x.fixedPeakWord);
        end
        zero=rates(2); scalePct=5*(rates(3)-rates(1))-100;
        stable=abs(zero)<=2 && abs(scalePct)<=2 && sum(valids)==5100 && max(epochs)==1 && sum(losts)==0 && ~any(clips+alarms) && sum(sats)==0;
        strict=stable && sum(goods)==3400 && ~any(flss+revs) && max(pMax)<50;
        hRows{end+1}=struct('unit',u,'Q',Q,'zero',round(zero,4),'scalePct',round(scalePct,4),...
            'valid',sum(valids),'epoch',max(epochs),'lostAfterFirst',sum(losts),'good',sum(goods),...
            'rev',sum(revs),'fls',sum(flss),'poleRMS',round(rms(pRms),2),'maxPolePPM',round(max(pMax),2),...
            'alarm',sum(alarms),'clips',sum(clips),'satTotal',sum(sats),'peakWord',max(pks),'strict',double(strict)); %#ok<AGROW>
        fprintf('Hot99 u=%3d Q=%5d | zero=%+.4f scale=%+.3f%% ep=%d lost=%d good=%d/3400 fls=%d maxPPM=%.1f sat=%d pk=%d strict=%d\n',...
            u,Q,zero,scalePct,max(epochs),sum(losts),sum(goods),sum(flss),max(pMax),sum(sats),max(pks),strict);
    end
end
Thot=struct2table([hRows{:}]);
writetable(Thot,fullfile(dest,'hot99_triplets.csv'));

% === 2) 全 C 组 (u=50/100 x g=7/9) ===
cRows={}; eRows={};
for u=[50 100]
    for gId=[7 9]
        rates=zeros(3,1); valids=zeros(3,1); goods=zeros(3,1); revs=zeros(3,1); flss=zeros(3,1);
        pPre=zeros(3,1); pSt=zeros(3,1); t50=zeros(3,1);
        epochs=zeros(3,1); alarms=zeros(3,1); clips=zeros(3,1); sats=zeros(3,1); pks=zeros(3,1);
        for rIdx=1:3
            j=rIdx-2;
            nm=sprintf('C99_u%d_g%d_j%d',u,gId,j);
            cf=fullfile(cache,[nm '.mat']);
            [p,b]=case93(200,u,gId,j);
            p.Q=30000; p.tempC=25-17*(gId==9); p.tempRate=10*(gId==9); b.rate=p.tempRate; p.frames=3740;
            if isfile(cf)
                x=load(cf);
            else
                in=input99(m,p,b,3,3,0,32768,98010);
                x=capture97(sim(in),p,b);
                save(cf,'-struct','x');
            end
            if u==50 && j==0, savedTraces{end+1}=x; end %#ok<AGROW>
            t=x.r.t; I=t>1.2 & t<=2.2;
            s=600e-6*(t>=0.65) - 0.0012*(gId==7)*(t>=1.7);
            eA=1e6*(x.mp.fitA./(p.pa*(1+s))-1); eB=1e6*(x.mp.fitB./(p.pb*(1-s))-1);
            eAll=max(abs([eA eB]),[],2);
            Iedge=find(t>=1.7 & t<=2.2); badEdge=eAll(Iedge)>=50 | x.mp.pilotValid(Iedge)==0;
            lastBad=max([0;find(badEdge)]); t50(rIdx)=lastBad;
            eRows{end+1}=struct('unit',u,'g',gId,'omega',j*10,'firstErrorPPM',round(eAll(Iedge(1)),2),...
                'badFrames',nnz(badEdge),'settle50_ms',round(lastBad/1.7,2),'censored',double(badEdge(end)),...
                'maxPreEdgePPM',round(max(eAll(t>1.2 & t<1.65)),2),'maxLast100PPM',round(max(eAll(Iedge(end-169:end))),2),...
                'satTotal',sum(x.fixedSatTotal)); %#ok<AGROW>
            av=x.angleValid>0;
            rates(rIdx)=ols_rate(x.angle_corr,t,I); valids(rIdx)=nnz(av(I));
            goods(rIdx)=nnz(x.motion(I)==j & j~=0); revs(rIdx)=nnz(x.motion(I)*j<0);
            flss(rIdx)=nnz(x.motion(I)~=0 & j==0);
            pPre(rIdx)=max(eAll(t>1.2 & t<1.65));
            Isteady=I; if gId==7, Isteady=I & (t<1.7 | t>1.705); end
            pSt(rIdx)=max(eAll(Isteady));
            epochs(rIdx)=max(x.epoch); alarms(rIdx)=nnz(x.mp.delayAlarm(I));
            clips(rIdx)=sum(x.r.clips); sats(rIdx)=sum(x.fixedSatTotal); pks(rIdx)=max(x.fixedPeakWord);
        end
        zero=rates(2); scalePct=5*(rates(3)-rates(1))-100;
        cRows{end+1}=struct('unit',u,'g',gId,'zero',round(zero,4),'scalePct',round(scalePct,4),...
            'valid',sum(valids),'good',sum(goods),'rev',sum(revs),'fls',sum(flss),...
            'preEdgeMaxPPM',round(max(pPre),2),'steadyMaxPPM',round(max(pSt),2),...
            'maxSettleFrames',max(t50),'maxSettle_ms',round(max(t50)/1.7,2),...
            'epoch',max(epochs),'alarm',sum(alarms),'clips',sum(clips),'satTotal',sum(sats),'peakWord',max(pks)); %#ok<AGROW>
        fprintf('Pole99 u=%3d g=%d | zero=%+.4f scale=%+.3f%% good=%d/3400 fls=%d stPPM=%.1f settle=%df sat=%d\n',...
            u,gId,zero,scalePct,sum(goods),sum(flss),max(pSt),max(t50),sum(sats));
    end
end
Tc=struct2table([cRows{:}]); Te=struct2table([eRows{:}]);
writetable(Tc,fullfile(dest,'pole99_cases.csv'));
writetable(Te,fullfile(dest,'pole99_edges.csv'));

% === 3) 全 D 组 (-40..+85 C 8 条完整斜坡) ===
dRows={};
for Q=[30000 24000]
    for slope=[-20 -10 10 20]
        T0=-40+125*(slope<0); secs=125/abs(slope);
        nm=sprintf('D99_Q%d_s%d',Q,slope);
        cf=fullfile(cache,[nm '.mat']);
        [p,b]=case93(200,50,1,0);
        p.Q=Q; p.tempC=T0; p.tempRate=slope; b.rate=slope; p.frames=round(1700*secs);
        if isfile(cf)
            x=load(cf);
        else
            in=input99(m,p,b,3,3,0,32768,98010);
            x=capture97(sim(in),p,b);
            save(cf,'-struct','x');
        end
        if Q==30000 && slope==20, savedTraces{end+1}=x; end %#ok<AGROW>
        t=x.r.t; I=t>0; av=x.angleValid>0; idx=find(av,1,'first'); post=(1:numel(t))'>=idx;
        eA=1e6*(x.mp.fitA/p.pa-1); eB=1e6*(x.mp.fitB/p.pb-1);
        J=x.r.temp>=84 & x.mp.pilotValid>0;
        hotMax=max([NaN;abs(eA(J));abs(eB(J))],[],'omitnan');
        allMax=max([NaN;abs(eA(x.mp.pilotValid>0 & t>1.0));abs(eB(x.mp.pilotValid>0 & t>1.0))],[],'omitnan');
        dRows{end+1}=struct('Q',Q,'slope',slope,'T0',T0,'Tend',round(x.r.temp(end),2),...
            'frames',nnz(I),'valid',nnz(av(I)),'first_s',round((idx-1)/1700,3),...
            'lostAfterLock',nnz(post & ~av),'epochs',max(x.epoch),'fls',nnz(x.motion(I)),...
            'alarm',nnz(x.mp.delayAlarm(I)),'hotFrames',nnz(J),'hotMaxPPM',round(hotMax,2),...
            'allPost1sMaxPPM',round(allMax,2),'clips',sum(x.r.clips),'satTotal',sum(x.fixedSatTotal),'peakWord',max(x.fixedPeakWord)); %#ok<AGROW>
        fprintf('Ramp99 Q=%5d slope=%+3d | lost=%d ep=%d fls=%-3d hotMax=%.1f allMax=%.1f sat=%d pk=%d\n',...
            Q,slope,nnz(post&~av),max(x.epoch),nnz(x.motion(I)),hotMax,allMax,sum(x.fixedSatTotal),max(x.fixedPeakWord));
    end
end
clear clM;
Td=struct2table([dRows{:}]);
writetable(Td,fullfile(dest,'pole99_ramps.csv'));
res=struct('hot',Thot,'pole',Tc,'edges',Te,'ramps',Td,'traces',{savedTraces});
end

function v=ols_rate(a,t,I)
w=t(I)-mean(t(I)); z=a(I); v=1e6*(w'*(z-z(1)))/(w'*w);
end
