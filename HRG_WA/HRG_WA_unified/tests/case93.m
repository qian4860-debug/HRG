function [p,b]=case93(n,unit,g,j)
% j= -1,0,+1. g=1:6 blind, 7:10 differential, 11:12 dynamic.
assert(ismember(g,1:12) && ismember(j,-1:1));
[p,~,b]=case92(n,unit,50);
beta=[53.4375 53.4375 53.4375 52.5 54.375 28.125 53.4375 39.375 53.4375 53.4375 53.4375 28.125];
rate=[0 20 -20 10 -10 0 0 0 10 0 0 0];
p.seedOffset=73000+100*n+unit+g;p.tempRate=rate(g);p.tempC=25-1.7*rate(g);
p.betaDeg=beta(g);p.omega=j*1e-5;
if g>10,p.frames=round(8.6*1700);p.omega=1e-5;end
b.seed=p.seedOffset;b.beta=p.betaDeg;b.rate=p.tempRate;b.omega=p.omega*1e6;
b.id=g;b.phase=pilot92(p);
end
