function T=verify95_hot(dest)
% 恒温 85 摄氏度下独立核对末秒资格与误发布，不并入斜坡判定。
% Constant +85 C endpoints to resolve missing descending-ramp pilot coverage.
% Separate diagnostic, never replaces a ramp or relaxes its qualification.
if nargin==0,dest=fileparts(mfilename('fullpath'));end
m='WA95_FixedCIC_Nav_N200';load_system(m);cl=onCleanup(@()close_system(m,0));rows={};
for Q=[30000 24000]
    [p,b]=case93(200,50,1,0);p.Q=Q;p.tempC=85;p.frames=5100;
    in=input95_pipe(m,p,b,2217,2);cfg=names92(p,b.phase,frozen92(200,50),"clean");
    for a=fieldnames(cfg)',in=in.setVariable(a{1},cfg.(a{1}),'Workspace',m);end
    y=sim(in);[r,z]=capture94(y,p.frames);I=r.t>2;
    valid=y.yout.getElement(37).Values.Data(:);d=y.yout.getElement(65).Values.Data(:);
    A=1e6*(z.fitA/p.pa-1);B=1e6*(z.fitB/p.pb-1);J=I & z.pilotValid>0;
    assert(nnz(I)==1700 && max(abs(r.temp(I)-85))<.001);
    rows{end+1}=struct('Q',Q,'tempC',85,'expectedShiftHz',60*p.tSlope,'frames',nnz(I),...
      'pilotValid',nnz(J),'angleValid',nnz(valid(I)),'alarms',nnz(z.delayAlarm(I)),...
      'fls',nnz(d(I)),'rmsPolePPM',sqrt(mean([A(J);B(J)].^2)),...
      'maxPolePPM',max([NaN;abs(A(J));abs(B(J))],[],'omitnan'),'clips',sum(r.clips)); %#ok<AGROW>
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,'thermal95_hot.csv'));disp(T);
end
