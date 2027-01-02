function res=verify97_direction(dest,cache)
% 轨道 P0-4：低速方向状态联合估计验证：
% 1) 同种子静态 (5/7.5/10 urad) + 毛刺 (12/20/40 urad/s) + 动态启停/反转 (2.2/5.0 urad)
%    全面对比 #95 基线、#96 后置否决与 #97 帕累托联合状态机；
% 2) 在 WA97_Nav_N200 闭环整机上跑全 4 组 8.6 s 动态启停反转 (u=50/100 x g=11/12)，
%    同步考核持续停车 (<=280 ms)、反向确认、正确发布率 (1700/1700)、反向错号与静默损失。
if nargin<1,dest=fullfile(fileparts(fileparts(mfilename('fullpath'))),'tests');end
if nargin<2,cache=fullfile(tempdir,'wa97_cache');end
if ~isfolder(cache),mkdir(cache);end

tmpDir=fullfile(tempdir,'wa97_slprj_dir');
if ~isfolder(tmpDir),mkdir(tmpDir);end
Simulink.fileGenControl('set','CacheFolder',tmpDir,'CodeGenFolder',tmpDir);

% === Part 1: 严格同种子压力对照 (#95 Base vs #96 Post-Veto vs #97 Pareto) ===
orig=rng; keep=onCleanup(@()rng(orig));
rng(97401,'twister');
fs=1700; dt=1/fs;
w80=(1:136)'-68.5; w80=w80/(sum(w80.^2)*dt);
w480=(1:816)'-408.5; w480=w480/(sum(w480.^2)*dt);

nSt=50; stSigs=[5.0 7.5 10.0];
stTraces=cell(3,nSt);
for si=1:3
    for tr=1:nSt
        th=stSigs(si)*1e-3*randn(17000,1);
        stTraces{si,tr}=[filter(flipud(w80),1,th),filter(flipud(w480),1,th)];
    end
end
nGl=30; glVals=[12.0 20.0 40.0];
glTraces=cell(3,nGl);
for gi=1:3
    for tr=1:nGl
        th=5.0e-3*randn(17000,1);
        rate=zeros(17000,1); rate(5101:5134)=glVals(gi)*1e-3;
        th=th+cumsum(rate)*dt;
        glTraces{gi,tr}=[filter(flipud(w80),1,th),filter(flipud(w480),1,th)];
    end
end
nDy=30; dySigs=[2.2 5.0];
Ndy=round(8.6*fs);
wProf=zeros(Ndy,1); wProf(3741:6460)=-0.010; wProf(9181:11900)=-0.010; wProf(11901:end)=0.010;
thBase=cumsum(wProf)*dt;
dyTraces=cell(2,nDy);
for si=1:2
    for tr=1:nDy
        th=thBase+dySigs(si)*1e-3*randn(Ndy,1);
        dyTraces{si,tr}=[filter(flipud(w80),1,th),filter(flipud(w480),1,th)];
    end
end

readySt=ones(17000,1); blankSt=zeros(17000,1);
readyDy=ones(Ndy,1); blankDy=zeros(Ndy,1);
stressRows={};
methods={'WA95_Base','WA96_PostVeto','WA97_Pareto'};
for mi=1:3
    stF=[0 0 0];
    for si=1:3
        for tr=1:nSt
            r8=stTraces{si,tr}(:,1); r4=stTraces{si,tr}(:,2);
            d=run_method(mi,r8,r4,readySt,readySt,blankSt);
            stF(si)=stF(si)+nnz(d~=0);
        end
    end
    glF=[0 0 0];
    for gi=1:3
        for tr=1:nGl
            r8=glTraces{gi,tr}(:,1); r4=glTraces{gi,tr}(:,2);
            d=run_method(mi,r8,r4,readySt,readySt,blankSt);
            glF(gi)=glF(gi)+nnz(d~=0);
        end
    end
    for si=1:2
        stopT=zeros(nDy,1); revOpp=zeros(nDy,1); revHit=zeros(nDy,1); lateOK=0; miss=0;
        for tr=1:nDy
            r8=dyTraces{si,tr}(:,1); r4=dyTraces{si,tr}(:,2);
            d=run_method(mi,r8,r4,readyDy,readyDy,blankDy);
            segStop=d(6461:9180); lastNz=find(segStop~=0,1,'last');
            if isempty(lastNz), stopT(tr)=0; else, stopT(tr)=lastNz/1.7; end
            segRev=d(11901:end); revOpp(tr)=nnz(segRev<0);
            hit=find(segRev==1,1,'first'); if isempty(hit), revHit(tr)=NaN; else, revHit(tr)=hit/1.7; end
            lateOK=lateOK+nnz(d(4761:6460)==-1)+nnz(d(7481:9180)==0)+nnz(d(10201:11900)==-1)+nnz(d(12921:14620)==1);
            miss=miss+nnz(d(4761:6460)==0)+nnz(d(10201:11900)==0)+nnz(d(12921:14620)==0);
        end
        stressRows{end+1}=struct('method',string(methods{mi}),'noiseUrad',dySigs(si),...
            'staticFalse5',stF(1),'staticFalse7p5',stF(2),'staticFalse10',stF(3),...
            'glitch12',glF(1),'glitch20',glF(2),'glitch40',glF(3),...
            'lateOK',lateOK,'lateTotal',nDy*4*1700,'silenceLoss',miss,...
            'stopMean_ms',round(mean(stopT),2),'stopMax_ms',round(max(stopT),2),...
            'revOppMean',round(mean(revOpp),2),'revHitMean_ms',round(mean(revHit,'omitnan'),2)); %#ok<AGROW>
    end
end
Tstress=struct2table([stressRows{:}]);
writetable(Tstress,fullfile(dest,'direction97_stress.csv'));

% === Part 2: WA97_Nav_N200 闭环 8.6 s 动态启停与反转 (u=50/100 x g=11/12) ===
m='WA97_Nav_N200'; load_system(m); clM=onCleanup(@()close_system(m,0));
evRows={}; traces={};
points=round(1700*[2.2 3.8 5.4 7.0 8.6]);
targets=[-1 0 -1 1];
for unit=[50 100]
    for gId=[11 12]
        nm=sprintf('E97_u%d_g%d',unit,gId);
        cf=fullfile(cache,[nm '.mat']);
        [p,b]=case93(200,unit,gId,1);
        p.Q=30000; p.tempC=25; p.tempRate=0; b.rate=0; p.frames=round(8.6*1700);
        if isfile(cf)
            x=load(cf);
        else
            in=input97(m,p,b,3,3,0,32768);
            x=capture97(sim(in),p,b);
            save(cf,'-struct','x');
        end
        traces{end+1}=x; %#ok<AGROW>
        a=x.angleValid>0; t=x.r.t;
        satTot=sum(x.fixedSatTotal);
        for n=1:4
            I=points(n)+1:points(n+1);
            b0=x.motion(I);
            right=(b0==targets(n));
            late=right & a(I);
            hit=first_idx(right);
            locked=first_idx(movsum(double(right),[84 0])==85);
            lastBad=max([0;find(~right)]);
            evRows{end+1}=struct('unit',unit,'g',gId,'betaDeg',p.betaDeg,'event',n,'target',targets(n),...
                'first_ms',round((hit-1)/1.7,2),'stable50_ms',round((locked-85)/1.7,2),...
                'settle_ms',round(lastBad/1.7,2),'lateValidOK',nnz(late(end-1699:end)),...
                'wrong',nnz(b0*targets(n)<0),'falseStop',nnz(targets(n)==0 & b0~=0),...
                'missing',nnz(targets(n)~=0 & b0==0),'valid',nnz(a(I)),...
                'rateLate',round(ols_rate(x.angle_corr,t,I(end-1699:end)),4),...
                'satTotal',satTot); %#ok<AGROW>
        end
        fprintf('Dir97 %s done: sat=%d\n',nm,satTot);
    end
end
clear clM;
Tev=struct2table([evRows{:}]);
writetable(Tev,fullfile(dest,'events97_200.csv'));
res=struct('stress',Tstress,'events',Tev,'traces',{traces});
end

function d=run_method(mi,r8,r4,rdy,av,blk)
if mi==1
    d=fixed95_direction(r8,r4,rdy,av,blk);
elseif mi==2
    d0=fixed95_direction(r8,r4,rdy,av,blk);
    d=publish96(r8,d0);
else
    d=fixed97_direction(r8,r4,rdy,av,blk);
end
end

function v=ols_rate(a,t,I)
w=t(I)-mean(t(I)); z=a(I); v=1e6*(w'*(z-z(1)))/(w'*w);
end

function k=first_idx(a)
k=find(a,1); if isempty(k), k=NaN; end
end
