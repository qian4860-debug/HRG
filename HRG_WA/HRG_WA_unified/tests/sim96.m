function sim96(cache,batches)
% 工程外缓存。已完成的工况仅核验参数，防止覆盖或按旧参数续跑。
if nargin<2,batches=1:6;end
if ~isfolder(cache),mkdir(cache);end
m='WA96_Nav_N200';load_system(m);cl=onCleanup(@()close_system(m,0));
list=plan96(any(batches>6));for k=find(ismember(list.batch,batches))'
 row=list(k,:);f=fullfile(cache,[char(row.name) '.mat']);
 if isfile(f),z=load(f,'row');assert(isequaln(row,z.row));continue,end
 [p,b]=case93(200,row.unit,row.g,row.j);p.Q=row.Q;p.tempC=row.T;p.tempRate=row.slope;
 b.rate=row.slope;p.frames=row.frames;
 in=input96(m,p,b);a=coeff96(row.arm,row.cal);
 for nm=fieldnames(a)',in=in.setVariable(nm{1},a.(nm{1}),'Workspace',m);end
 x=capture96(sim(in),p,b);x.row=row;
 assert(max(abs(x.r.temp-(row.T+x.r.t*row.slope)))<1e-4);
 tmp=[f '.tmp.mat'];save(tmp,'-struct','x');movefile(tmp,f);
 fprintf('%s angle=%d/%d thermal=%d alarm=%d\n',char(row.name),nnz(x.angleValid),row.frames,nnz(x.r.thermalOK),nnz(x.mp.delayAlarm));
end
end
