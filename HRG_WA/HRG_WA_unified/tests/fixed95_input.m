function in=fixed95_input(m,p,b,opts)
% 配置第 95 号定点整机及单表资格，保留第 94 号物理刺激。
% #94 case, propagation and noise settings retained for #95 scalar Nav.
if nargin<4,opts=struct;end
in=input94(m,p,b,opts); scenario="clean";
if isfield(opts,'scenario'),scenario=opts.scenario;end
cfg=names92(p,b.phase,frozen92(p.n91,b.unit),scenario);
for key=fieldnames(cfg)'
    in=in.setVariable(key{1},cfg.(key{1}),'Workspace',m);
end
end
