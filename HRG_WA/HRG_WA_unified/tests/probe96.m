function probe96(cache)
% 延长旧整机恒温至六秒以区分未启动和持续失效，不回写 95 号。
m='WA95_FixedCIC_Nav_N200';load_system(m);cl=onCleanup(@()close_system(m,0));
for Q=[30000 24000]
 f=fullfile(cache,sprintf('old_%d.mat',Q));if isfile(f),continue,end
 [p,b]=case93(200,50,1,0);p.Q=Q;p.tempC=85;p.frames=10200;
 x=capture96(sim(input96(m,p,b)),p,b);save(f,'-struct','x');
end
end
