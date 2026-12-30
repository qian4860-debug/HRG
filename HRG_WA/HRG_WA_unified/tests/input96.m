function in=input96(m,p,b)
% 沿用 2217、14 位 DAC、双音和第 92 号单表独立资格。
in=input95_pipe(m,p,b,2217,2);
cfg=names92(p,b.phase,frozen92(p.n91,b.unit),"clean");
for a=fieldnames(cfg)',in=in.setVariable(a{1},cfg.(a{1}),'Workspace',m);end
end
