function res=verify97_cal(dest,cache)
% 轨道 P0-1（提升为根前置）：ADC/DAC 动态传递机理、偶次防互调双音 (6,12) 与独立扫幅奇数 15 阶标定泛化验证。
% 1) cal97_mechanism.csv：定量对比 (5,9) vs (6,12) 导频互调、双音可分离性、+85C 热泄漏，
%    以及 WA96_sin3pi 与 Unseen_atan_sin4pi 两种器件下 deg-7 vs deg-15 独立扫幅残差；
% 2) cal97_transfer.csv：WA97_Nav_N200 全闭环三速组（WA96_sin3pi 12 组 + Unseen_atan_sin4pi 6 组 = 18 组 54 次仿真）。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,cache=fullfile(tempdir,'wa97_cache');end
if ~isfolder(cache),mkdir(cache);end

tmpDir=fullfile(tempdir,'wa97_slprj_cal');
if ~isfolder(tmpDir),mkdir(tmpDir);end
Simulink.fileGenControl('set','CacheFolder',tmpDir,'CodeGenFolder',tmpDir);

% === Part 1: 机理与独立扫幅残差量化表 (cal97_mechanism.csv) ===
p=case93(200,50,1,0); v=pipe95(2217);
mechRows={};
xEval=linspace(-0.45,0.45,2001)';
nTick=(0:199)'; ph=2*pi*nTick/200;
win=(1-cos(ph)).^2;
for unseen=0:1
    modelName='WA96_sin3pi'; if unseen==1, modelName='Unseen_atan_sin4pi'; end
    for id='AB'
        sgn=1-2*(id=='B');
        fDist=@(u) u + v.p95_inl*cos(3*acos(u)) ...
            + v.p95_spur*(0.9*cos(5*acos(u)) + 0.1*sgn*sin(3*pi*u)) ...
            + double(unseen)*v.p95_spur*(0.35*sgn*sin(4*pi*u) + 0.30*sgn*atan(3*u));
        for calMode=[1 2 3]
            c=coeff97(3,calMode,unseen,32768);
            k15=arrayfun(@(d)c.(sprintf('a97%s%d',id,d)),1:2:15)';
            applyCal=@(z) z + round((cos(acos(min(1,max(-1,z)))*(1:2:15))*k15)*2^24)/2^24;
            % 1) 带内电压残差 RMS / Peak
            yE=fDist(xEval);
            eIn=applyCal(yE)-xEval;
            % 2) (5,9) vs (6,12) 导频自身 1*f0 互调杂散 (uV)
            s59=0.12*(cos(5*ph)+cos(9*ph));
            s612=0.12*(cos(6*ph)+cos(12*ph));
            o59=applyCal(fDist(s59));
            o612=applyCal(fDist(s612));
            spur59=abs(sum(o59.*exp(-1j*ph))*2/200)*1e6;
            spur612=abs(sum(o612.*exp(-1j*ph))*2/200)*1e6;
            % 3) 载波(0.15V) + 导频联合正交 1*f0 杂散 (uV)
            car=0.15*cos(ph);
            c59=applyCal(fDist(car+s59))-applyCal(fDist(car));
            c612=applyCal(fDist(car+s612))-applyCal(fDist(car));
            imd59=abs(sum(c59.*exp(-1j*ph))*2/200)*1e6;
            imd612=abs(sum(c612.*exp(-1j*ph))*2/200)*1e6;
            mechRows{end+1}=struct('device',string(modelName),'axis',string(id),'calMode',calMode,...
                'inBandRMS_uV',round(rms(eIn)*1e6,4),'inBandPeak_uV',round(max(abs(eIn))*1e6,4),...
                'pilotOnly1f0_59_uV',round(spur59,6),'pilotOnly1f0_612_uV',round(spur612,6),...
                'carrierPilotIMD_59_uV',round(imd59,4),'carrierPilotIMD_612_uV',round(imd612,4)); %#ok<AGROW>
        end
    end
end
Tmech=struct2table([mechRows{:}]);
writetable(Tmech,fullfile(dest,'cal97_mechanism.csv'));

% === Part 2: WA97_Nav_N200 闭环三速组标定对照 ===
m='WA97_Nav_N200'; load_system(m); clM=onCleanup(@()close_system(m,0));
pairRows={}; caseRows={}; savedTraces={};
jobs={};
% WA96_sin3pi: u=50/100 x g=1/6 x cal=1/2/3 (12 triplets)
for u=[50 100]
    for gId=[1 6]
        for cal=1:3
            jobs{end+1}=struct('unseen',0,'dev',"WA96_sin3pi",'unit',u,'g',gId,'cal',cal); %#ok<AGROW>
        end
    end
end
% Unseen_atan_sin4pi: u=50 x g=1/6 x cal=1/2/3 (6 triplets)
for gId=[1 6]
    for cal=1:3
        jobs{end+1}=struct('unseen',1,'dev',"Unseen_atan_sin4pi",'unit',50,'g',gId,'cal',cal); %#ok<AGROW>
    end
end

for ji=1:numel(jobs)
    jb=jobs{ji};
    rates=zeros(3,1); valids=zeros(3,1); goods=zeros(3,1); revs=zeros(3,1); flss=zeros(3,1);
    pRms=zeros(3,1); pMax=zeros(3,1); epochs=zeros(3,1); alarms=zeros(3,1); clips=zeros(3,1);
    sats=zeros(3,1); pks=zeros(3,1); pilots=zeros(3,1);
    for rIdx=1:3
        j=rIdx-2; % -1, 0, +1
        nm=sprintf('B97_un%d_u%d_g%d_c%d_j%d',jb.unseen,jb.unit,jb.g,jb.cal,j);
        cf=fullfile(cache,[nm '.mat']);
        [p,b]=case93(200,jb.unit,jb.g,j);
        p.Q=30000; p.tempC=25; p.tempRate=0; b.rate=0; p.frames=3740;
        if isfile(cf)
            x=load(cf);
        else
            in=input97(m,p,b,3,jb.cal,jb.unseen,32768);
            x=capture97(sim(in),p,b);
            save(cf,'-struct','x');
        end
        if jb.cal==3 && j==0 && jb.unit==50 && jb.g==1
            savedTraces{end+1}=x; %#ok<AGROW>
        end
        t=x.r.t; I=t>1.2 & t<=2.2;
        av=x.angleValid>0;
        rates(rIdx)=ols_rate(x.angle_corr,t,I);
        valids(rIdx)=nnz(av(I));
        goods(rIdx)=nnz(x.motion(I)==j & j~=0);
        revs(rIdx)=nnz(x.motion(I)*j<0);
        flss(rIdx)=nnz(x.motion(I)~=0 & j==0);
        eA=1e6*(x.mp.fitA(I)/p.pa-1); eB=1e6*(x.mp.fitB(I)/p.pb-1);
        pRms(rIdx)=rms([eA;eB]); pMax(rIdx)=max(abs([eA;eB]));
        epochs(rIdx)=max(x.epoch); alarms(rIdx)=nnz(x.mp.delayAlarm(I));
        clips(rIdx)=sum(x.r.clips); sats(rIdx)=sum(x.fixedSatTotal);
        pks(rIdx)=max(x.fixedPeakWord); pilots(rIdx)=nnz(x.mp.pilotValid(I));
        caseRows{end+1}=struct('source',string(nm),'device',jb.dev,'unseen',jb.unseen,...
            'unit',jb.unit,'g',jb.g,'betaDeg',p.betaDeg,'cal',jb.cal,'omega',j*10,...
            'rate',round(rates(rIdx),4),'valid',valids(rIdx),'good',goods(rIdx),...
            'rev',revs(rIdx),'fls',flss(rIdx),'poleRMS',round(pRms(rIdx),2),...
            'maxPolePPM',round(pMax(rIdx),2),'satTotal',sats(rIdx),'peakWord',pks(rIdx)); %#ok<AGROW>
    end
    zero=rates(2);
    scalePct=5*(rates(3)-rates(1))-100;
    stable=abs(zero)<=2 && abs(scalePct)<=2 && sum(valids)==5100 && max(epochs)==1 && ~any(clips+alarms) && sum(sats)==0;
    strict=stable && sum(goods)==3400 && ~any(flss+revs) && max(pMax)<50;
    pairRows{end+1}=struct('device',jb.dev,'unseen',jb.unseen,'unit',jb.unit,'g',jb.g,'betaDeg',p.betaDeg,...
        'cal',jb.cal,'zero',round(zero,4),'scalePct',round(scalePct,4),'valid',sum(valids),...
        'good',sum(goods),'rev',sum(revs),'fls',sum(flss),'poleRMS',round(rms(pRms),2),...
        'maxPolePPM',round(max(pMax),2),'pilot',sum(pilots),'epoch',max(epochs),...
        'alarm',sum(alarms),'clips',sum(clips),'satTotal',sum(sats),'peakWord',max(pks),'strict',double(strict)); %#ok<AGROW>
    fprintf('Cal97 %-18s u=%3d g=%d cal=%d | zero=%+.4f scale=%+.3f%% good=%d/3400 fls=%d maxPPM=%.1f sat=%d strict=%d\n',...
        jb.dev,jb.unit,jb.g,jb.cal,zero,scalePct,sum(goods),sum(flss),max(pMax),sum(sats),strict);
end
clear clM;
Tpair=struct2table([pairRows{:}]);
Tcase=struct2table([caseRows{:}]);
writetable(Tpair,fullfile(dest,'cal97_transfer.csv'));
writetable(Tcase,fullfile(dest,'cal97_cases.csv'));
res=struct('mechanism',Tmech,'transfer',Tpair,'cases',Tcase,'traces',{savedTraces});
end

function v=ols_rate(a,t,I)
w=t(I)-mean(t(I)); z=a(I); v=1e6*(w'*(z-z(1)))/(w'*w);
end
