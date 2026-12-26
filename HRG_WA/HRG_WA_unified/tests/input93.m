function [in,z]=input93(m,p,b,ef,track,scenario)
% Four independent scalar ports clocked at 1700 Hz. Only the physical C/V and
% the separate calibration fixture share the test perturbation.
if nargin<6,scenario="missing";end
g=b.id;n=p.n91;
assert(ismember(ef,[0 1]) && ismember(track,[0 1]) && b.n==n);
if startsWith(m,'WA93_Nav')
    in=input91(m,p,2);
    cfg=names92(p,b.phase,frozen92(n,b.unit),scenario);
    for key=fieldnames(cfg)',in=in.setVariable(key{1},cfg.(key{1}),'Workspace',m);end
else
    in=input91(m,p,2);
end
a=0;flip=0;
if g==7,a=.0006;flip=-2*a;end
if g==8,a=-.0006;end
if g==9,a=.0006;end
for kv={'ef93',ef;'track93',track;'motion93',double(g>10);'step93',a;'flip93',flip}'
    in=in.setVariable(kv{1},kv{2},'Workspace',m);
end
time=(0:p.frames)'/1700;z.d=a*(time>=.65)+flip*(time>=1.7);
[z.ia,z.qa,z.ib,z.qb]=witness93_phase(p,z.d,-z.d,b.seed+300000);
ds=Simulink.SimulationData.Dataset;
tt=time;tt(2:end)=tt(2:end)-.1/1700;
for k={'ia','qa','ib','qb'}
    x=z.(k{1});ds=ds.addElement(timeseries([x;x(end)],[tt;time(end)+1/1700]));
end
in=in.setExternalInput(ds);
end
