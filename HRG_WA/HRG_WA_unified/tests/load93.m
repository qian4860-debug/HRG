function x=load93(cache,n,unit,g,ef,track,j)
if g<=6
    assert(track==0);
    f=sprintf('blind%d_%d_%d_%d_%d.mat',n,unit,ef,g,j);
else
    f=sprintf('dual%d_%d_%d_%d_%d_%d.mat',n,unit,g,ef,track,j);
end
x=load(fullfile(cache,f));[p,b]=case93(n,unit,g,j);
assert(isequaln(x.p,p) && isequaln(x.b,b));
assert(isequal(x.r.t,(0:p.frames)'/1700));
if g>6,assert(ef==x.ef && track==x.track && all(x.a.err<1e-7) && x.a.err(4)==0);end
end
