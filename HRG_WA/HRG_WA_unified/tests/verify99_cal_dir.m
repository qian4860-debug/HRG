function res=verify99_cal_dir(dest,cache)
% #99 轨道 A+B：
% 1) WA99_Nav_N200 全数字链高裕度零三角 Guard 闭环标定（WA96_sin3pi 4 组 + Unseen_atan_sin4pi 2 组 + 4 种子 8 组重复性）；
% 2) 冷启排空帕累托 WA99_Fixed_Direction 闭环 E 组 4x8.6 s 动态启停反转 (4/4 <=280 ms) 及五代同种子压力对照。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,cache=fullfile(tempdir,'wa99_cache');end
if ~isfolder(cache),mkdir(cache);end

tmpDir=fullfile(tempdir,'wa99_slprj_cd');
if ~isfolder(tmpDir),mkdir(tmpDir);end
Simulink.fileGenControl('set','CacheFolder',tmpDir,'CodeGenFolder',tmpDir);

m='WA99_Nav_N200'; load_system(m); clM=onCleanup(@()close_system(m,0));
savedTraces={};

% === Part 1: WA96_sin3pi (4 triplets) + Unseen_atan_sin4pi (2 triplets) ===
jobs={ ...
    0,"WA96_sin3pi",50,1; 0,"WA96_sin3pi",50,6; ...
    0,"WA96_sin3pi",100,1; 0,"WA96_sin3pi",100,6; ...
    1,"Unseen_atan_sin4pi",50,1; 1,"Unseen_atan_sin4pi",50,6};
pairRows={};
for ji=1:size(jobs,1)
    [unseen,dev,unit,gId]=jobs{ji,:};
    rates=zeros(3,1); valids=zeros(3,1); goods=zeros(3,1); revs=zeros(3,1); flss=zeros(3,1);
    pRms=zeros(3,1); pMax=zeros(3,1); epochs=zeros(3,1); alarms=zeros(3,1); clips=zeros(3,1);
    sats=zeros(3,1); pks=zeros(3,1);
    for rIdx=1:3
        j=rIdx-2;
        nm=sprintf('B99_un%d_u%d_g%d_j%d',unseen,unit,gId,j);
        cf=fullfile(cache,[nm '.mat']);
        [p,b]=case93(200,unit,gId,j);
        p.Q=30000; p.tempC=25; p.tempRate=0; b.rate=0; p.frames=3740;
        if isfile(cf)
            x=load(cf);
        else
            in=input99(m,p,b,3,3,unseen,32768,98010);
            x=capture97(sim(in),p,b);
            save(cf,'-struct','x');
        end
        if j==0 && unit==50 && gId==1
            savedTraces{end+1}=x; %#ok<AGROW>
        end
        t=x.r.t; I=t>1.2 & t<=2.2; av=x.angleValid>0;
        rates(rIdx)=ols_rate(x.angle_corr,t,I);
        valids(rIdx)=nnz(av(I));
        goods(rIdx)=nnz(x.motion(I)==j & j~=0);
        revs(rIdx)=nnz(x.motion(I)*j<0);
        flss(rIdx)=nnz(x.motion(I)~=0 & j==0);
        eA=1e6*(x.mp.fitA(I)/p.pa-1); eB=1e6*(x.mp.fitB(I)/p.pb-1);
        pRms(rIdx)=rms([eA;eB]); pMax(rIdx)=max(abs([eA;eB]));
        epochs(rIdx)=max(x.epoch); alarms(rIdx)=nnz(x.mp.delayAlarm(I));
        clips(rIdx)=sum(x.r.clips); sats(rIdx)=sum(x.fixedSatTotal); pks(rIdx)=max(x.fixedPeakWord);
    end
    zero=rates(2); scalePct=5*(rates(3)-rates(1))-100;
    stable=abs(zero)<=2 && abs(scalePct)<=2 && sum(valids)==5100 && max(epochs)==1 && ~any(clips+alarms) && sum(sats)==0;
    strict=stable && sum(goods)==3400 && ~any(flss+revs) && max(pMax)<50;
    pairRows{end+1}=struct('device',dev,'unseen',unseen,'unit',unit,'g',gId,'betaDeg',p.betaDeg,...
        'zero',round(zero,4),'scalePct',round(scalePct,4),'valid',sum(valids),'good',sum(goods),...
        'rev',sum(revs),'fls',sum(flss),'poleRMS',round(rms(pRms),2),'maxPolePPM',round(max(pMax),2),...
        'epoch',max(epochs),'alarm',sum(alarms),'clips',sum(clips),'satTotal',sum(sats),...
        'peakWord',max(pks),'strict',double(strict)); %#ok<AGROW>
    fprintf('Cal99 %-18s u=%3d g=%d | zero=%+.4f scale=%+.3f%% good=%d/3400 fls=%d maxPPM=%.1f sat=%d strict=%d\n',...
        dev,unit,gId,zero,scalePct,sum(goods),sum(flss),max(pMax),sum(sats),strict);
end
Tcal=struct2table([pairRows{:}]);
writetable(Tcal,fullfile(dest,'cal99_transfer.csv'));

% === Part 2: 4 独立工装扫压种子可重复性 (8 triplets) ===
msRows={};
for swSeed=[98010 98020 98030 98040]
    for gId=[1 6]
        rates=zeros(3,1); sats=zeros(3,1); goods=zeros(3,1); flss=zeros(3,1);
        for rIdx=1:3
            j=rIdx-2;
            nm=sprintf('MS99_s%d_g%d_j%d',swSeed,gId,j);
            cf=fullfile(cache,[nm '.mat']);
            [p,b]=case93(200,50,gId,j);
            p.Q=30000; p.tempC=25; p.tempRate=0; b.rate=0; p.frames=3740;
            if isfile(cf)
                x=load(cf);
            else
                in=input99(m,p,b,3,3,0,32768,swSeed);
                x=capture97(sim(in),p,b);
                save(cf,'-struct','x');
            end
            t=x.r.t; I=t>1.2 & t<=2.2;
            rates(rIdx)=ols_rate(x.angle_corr,t,I);
            goods(rIdx)=nnz(x.motion(I)==j & j~=0);
            flss(rIdx)=nnz(x.motion(I)~=0 & j==0);
            sats(rIdx)=sum(x.fixedSatTotal);
        end
        zero=rates(2); scalePct=5*(rates(3)-rates(1))-100;
        msRows{end+1}=struct('sweepSeed',swSeed,'g',gId,'betaDeg',p.betaDeg,...
            'zero',round(zero,4),'scalePct',round(scalePct,4),'good',sum(goods),...
            'fls',sum(flss),'satTotal',sum(sats)); %#ok<AGROW>
    end
end
Tms=struct2table([msRows{:}]);
writetable(Tms,fullfile(dest,'cal99_multiseed.csv'));
fprintf('Cal99 MultiSeed (8 triplets): max|zero|=%.4f, scaleRMS=%.4f%%, minGood=%d, totFls=%d, totSat=%d\n',...
    max(abs(Tms.zero)),rms(Tms.scalePct),min(Tms.good),sum(Tms.fls),sum(Tms.satTotal));

% === Part 3: 闭环 8.6 s 动态启停反转 E 组 (u=50/100 x g=11/12) ===
evRows={};
points=round(1700*[2.2 3.8 5.4 7.0 8.6]); targets=[-1 0 -1 1];
for unit=[50 100]
    for gId=[11 12]
        nm=sprintf('E99_u%d_g%d',unit,gId);
        cf=fullfile(cache,[nm '.mat']);
        [p,b]=case93(200,unit,gId,1);
        p.Q=30000; p.tempC=25; p.tempRate=0; b.rate=0; p.frames=round(8.6*1700);
        if isfile(cf)
            x=load(cf);
        else
            in=input99(m,p,b,3,3,0,32768,98010);
            x=capture97(sim(in),p,b);
            save(cf,'-struct','x');
        end
        savedTraces{end+1}=x; %#ok<AGROW>
        a=x.angleValid>0; t=x.r.t; satTot=sum(x.fixedSatTotal);
        for n=1:4
            I=points(n)+1:points(n+1);
            b0=x.motion(I); right=(b0==targets(n)); late=right & a(I);
            hit=first_idx(right); locked=first_idx(movsum(double(right),[84 0])==85);
            lastBad=max([0;find(~right)]);
            evRows{end+1}=struct('unit',unit,'g',gId,'betaDeg',p.betaDeg,'event',n,'target',targets(n),...
                'first_ms',round((hit-1)/1.7,2),'stable50_ms',round((locked-85)/1.7,2),...
                'settle_ms',round(lastBad/1.7,2),'lateValidOK',nnz(late(end-1699:end)),...
                'wrong',nnz(b0*targets(n)<0),'falseStop',nnz(targets(n)==0 & b0~=0),...
                'missing',nnz(targets(n)~=0 & b0==0),'valid',nnz(a(I)),...
                'rateLate',round(ols_rate(x.angle_corr,t,I(end-1699:end)),4),'satTotal',satTot); %#ok<AGROW>
        end
        stMs=evRows{end-2}.settle_ms;
        fprintf('Dir99 %s done: stop=%.2f ms, sat=%d\n',nm,stMs,satTot);
    end
end
clear clM;
Tev=struct2table([evRows{:}]);
writetable(Tev,fullfile(dest,'events99_200.csv'));

% === Part 4: 五代方法同种子压力对照 (WA95 vs WA96 vs WA97 vs WA98_C2 vs WA99_FlushC2) ===
orig=rng; keep=onCleanup(@()rng(orig));
rng(97401,'twister');
fs=1700; dt=1/fs;
w80=(1:136)'-68.5; w80=w80/(sum(w80.^2)*dt);
w480=(1:816)'-408.5; w480=w480/(sum(w480.^2)*dt);
nSt=50; stSigs=[5.0 7.5 10.0]; stT=cell(3,nSt);
for si=1:3, for tr=1:nSt, th=stSigs(si)*1e-3*randn(17000,1); stT{si,tr}=[filter(flipud(w80),1,th),filter(flipud(w480),1,th)]; end, end
nGl=30; glV=[12 20 40]; glT=cell(3,nGl);
for gi=1:3, for tr=1:nGl, th=5e-3*randn(17000,1); r=zeros(17000,1); r(5101:5134)=glV(gi)*1e-3; th=th+cumsum(r)*dt; glT{gi,tr}=[filter(flipud(w80),1,th),filter(flipud(w480),1,th)]; end, end
nDy=30; dyS=[2.2 5.0]; Ndy=round(8.6*fs);
wP=zeros(Ndy,1); wP(3741:6460)=-0.010; wP(9181:11900)=-0.010; wP(11901:end)=0.010;
thB=cumsum(wP)*dt; dyT=cell(2,nDy);
for si=1:2, for tr=1:nDy, th=thB+dyS(si)*1e-3*randn(Ndy,1); dyT{si,tr}=[filter(flipud(w80),1,th),filter(flipud(w480),1,th)]; end, end
rSt=ones(17000,1); bSt=zeros(17000,1); rDy=ones(Ndy,1); bDy=zeros(Ndy,1);
methods={'WA95_Base','WA96_PostVeto','WA97_Pareto','WA98_C2','WA99_FlushC2'};
stressRows={};
for mi=1:5
    stF=[0 0 0]; for si=1:3, for tr=1:nSt, d=run_m(mi,stT{si,tr}(:,1),stT{si,tr}(:,2),rSt,rSt,bSt); stF(si)=stF(si)+nnz(d~=0); end, end
    glF=[0 0 0]; for gi=1:3, for tr=1:nGl, d=run_m(mi,glT{gi,tr}(:,1),glT{gi,tr}(:,2),rSt,rSt,bSt); glF(gi)=glF(gi)+nnz(d~=0); end, end
    for si=1:2
        stopT=zeros(nDy,1); revOpp=zeros(nDy,1); revHit=zeros(nDy,1); lateOK=0; miss=0;
        for tr=1:nDy
            d=run_m(mi,dyT{si,tr}(:,1),dyT{si,tr}(:,2),rDy,rDy,bDy);
            seg=d(6461:9180); lz=find(seg~=0,1,'last'); if isempty(lz),stopT(tr)=0;else,stopT(tr)=lz/1.7;end
            segR=d(11901:end); revOpp(tr)=nnz(segR<0); hit=find(segR==1,1,'first'); if isempty(hit),revHit(tr)=NaN;else,revHit(tr)=hit/1.7;end
            lateOK=lateOK+nnz(d(4761:6460)==-1)+nnz(d(7481:9180)==0)+nnz(d(10201:11900)==-1)+nnz(d(12921:14620)==1);
            miss=miss+nnz(d(4761:6460)==0)+nnz(d(10201:11900)==0)+nnz(d(12921:14620)==0);
        end
        stressRows{end+1}=struct('method',string(methods{mi}),'noiseUrad',dyS(si),...
            'staticFalse5',stF(1),'staticFalse7p5',stF(2),'staticFalse10',stF(3),...
            'glitch12',glF(1),'glitch20',glF(2),'glitch40',glF(3),...
            'lateOK',lateOK,'lateTotal',nDy*4*1700,'silenceLoss',miss,...
            'stopMean_ms',round(mean(stopT),2),'stopMax_ms',round(max(stopT),2),...
            'revOppMean',round(mean(revOpp),2),'revHitMean_ms',round(mean(revHit,'omitnan'),2)); %#ok<AGROW>
    end
end
Tstr=struct2table([stressRows{:}]);
writetable(Tstr,fullfile(dest,'direction99_stress.csv'));
res=struct('transfer',Tcal,'multiseed',Tms,'events',Tev,'stress',Tstr,'traces',{savedTraces});
end

function d=run_m(mi,r8,r4,rdy,av,blk)
if mi==1, d=fixed95_direction(r8,r4,rdy,av,blk);
elseif mi==2, d=publish96(r8,fixed95_direction(r8,r4,rdy,av,blk));
elseif mi==3, d=fixed97_direction(r8,r4,rdy,av,blk);
elseif mi==4, d=fixed98_direction(r8,r4,rdy,av,blk);
else, d=fixed99_direction(r8,r4,rdy,av,blk);
end
end

function v=ols_rate(a,t,I)
w=t(I)-mean(t(I)); z=a(I); v=1e6*(w'*(z-z(1)))/(w'*w);
end

function k=first_idx(a)
k=find(a,1); if isempty(k), k=NaN; end
end
