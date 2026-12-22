function T=stress86_thermal(cache,dest)
% 观测端失配反例。在冻结的25度、标称Q轨迹上另加共模相位斜率或幅比误差。
% 这是测量回放，不改真实机械过程。对比内生温度、有效Q和标称校准域的退出。
names={'Continuous','TDM_NonMux','TDM_Mux'};rows=struct([]);
for m=1:3
    model=['WA86_Thermal_' names{m}];assert(~bdIsLoaded(model));load_system(model);
    guard=onCleanup(@()close_system(model,0));
    a=load(fullfile(cache,sprintf('full86_m%d_7.mat',m)));r=a.r;
    for test=1:4
        shift=[0 .1 -.1 0];ratio=[1 1 1 1.002];I=r.t>.5;
        arg={r.phi2+4*pi*shift(test)*r.t,r.az,r.s3,r.E*ratio(test)^2};
        [temp,q,cm,ok,ap,ue,lag]=thermo86(arg{:},m);
        z=scalar86_replay(model,arg,1700);ref=[temp q cm ok ap ue lag];
        out=struct('mode',m,'caseID',test,'common_Hz',shift(test),'amplitude',ratio(test),...
            'tempBias_C',mean(temp(I)-r.temp(I)),'qBias_pct',100*mean(q(I)/a.p.Q-1),...
            'ready',nnz(ok(I)),'inQ',nnz(ok(I) & abs(q(I)-30000)<=375),...
            'maxDiff',max(abs(z-ref),[],'all'),'validDiff',nnz(z(:,4)~=ok));
        if isempty(rows),rows=out;else,rows(end+1)=out;end %#ok<AGROW>
    end
    clear guard
end
T=struct2table(rows);
writetable(T,fullfile(dest,'thermal86_fault.csv'));disp(T);
assert(max(T.maxDiff)<1e-7 && ~any(T.validDiff));
assert(all(abs(T.tempBias_C(T.common_Hz~=0))>.5) && all(T.inQ(T.caseID==4)==0));
end
