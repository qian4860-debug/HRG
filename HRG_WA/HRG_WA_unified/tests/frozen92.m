function f=frozen92(n,unit)
path=fullfile(fileparts(mfilename('fullpath')),sprintf('fit92_%d_%d.json',n,unit));
f=jsondecode(fileread(path));assert(f.n==n && f.center==unit && f.rank==25);
assert(isequal(size(f.weights),[25 3]) && all(isfinite(f.weights(:))));
end
