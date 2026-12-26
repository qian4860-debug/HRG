function r=review91(dest)
% 仅复核归档。断言保护证据完整性和评分口径，不将失败工况宣告为过门。
if nargin<1,dest=fullfile(fileparts(mfilename('fullpath')),'tests');end
get=@(n)readtable(fullfile(dest,[n '.csv']),'VariableNamingRule','preserve','TextType','string');
S=jsondecode(fileread(fullfile(dest,'strict91.json')));
assert(S.count==11 && S.non_scalar+S.matrix_gains+S.forbidden==0);
assert(isequal(sort([S.models.outputs]),[30*ones(1,7) 60*ones(1,4)]));
J=jsondecode(fileread(fullfile(dest,'strictAll91.json')));
assert(J.count>=85 && J.forbidden+J.matrix_gains+J.non_scalar==0);
assert(all(ismember({S.models.name},{J.models.name})));
A=get('audit90_rows91');B=get('audit90_native91');O=get('order91');
assert(height(A)==88 && all(A.recomputed==A.archived) && sum(A.recomputed)==18);
assert(height(B)==4 && max(abs(B.delta))<1e-7);
assert(height(O)==60 && all(O.neq(O.role==0)==0) && any(O.neq(O.role==1)>0));
C=get('compare91');assert(height(C)==300 && sum(C.samples)==146700 && ...
    all(C.pass==1 & C.maxAbs<=C.limit) && sum(C.neq(C.discrete==1))==0);
R=get('ring91');assert(height(R)==36 && max(abs(R.splitErr_mHz))<.002);
L=get('ring91_points');assert(nnz(L.train==0)==144);
H=get('settle91');assert(height(H)==12 && all(H.onePeriod==(H.endLSB<=.5)));
D=get('cv91');assert(height(D)==18 && all(D.guardPass==(D.guardLSB<=.5)));
P=get('pairs91');N=get('traces91');X=get('transfer91');Y=get('corrected91');
assert(height(P)==79 && height(X)==70 && nnz(P.n==0)==4 && nnz(P.n==800)==5);
checkpairs(P,N);checkpairs(X,Y);
M=get('mirror91');W=get('mirror91_rows');assert(height(W)==24 && height(M)==8);
for j=1:height(M)
    z=W(W.mode==M.mode(j) & W.n==M.n(j) & W.beta==M.beta(j),:);
    assert(isequal(z.j,[-1;0;1]) && abs(z.rate(2)-M.zero(j))<1e-8);
    assert(abs((z.rate(3)-z.rate(1))/20-M.scale(j))<1e-9);
    assert(isequal(sum([z.good z.rev z.fls z.valid z.clips]),[M.good(j) M.rev(j) M.fls(j) M.valid(j) M.clips(j)]));
end
assert(all(M.pass==(abs(M.zero)<=2 & abs(M.scale-1)<=.02 & M.good==3400 & ...
    M.rev+M.fls+M.clips==0 & M.valid==5100)));
nSamples=0;err=0;
for n=[200 256]
    a=get(sprintf('train91_%d',n));b=get(sprintf('trim91_%d',n));
    assert(height(a)==8 && isempty(intersect(a.seed,N.seed)) && isequal(b.term,[14;18;19]));
    assert(max(abs(a.zero-[a.constant a.cosMode a.sinMode]*b.delta-a.residual))<1e-8);
    V=get(sprintf('isolate91_%d',n));assert(height(V)==12);
    assert(abs(V.rate(V.variant=="nominal")-X.zero(X.id==2 & X.n==n))<1e-7);
    for f={'linked91','retuned91'}
        v=get(sprintf('%s_%d',f{1},n));
        assert(height(v)==360 && isequal(v.port,repmat((1:60)',6,1)) && ...
            all(v.frames==3741) && all(v.pass==1) && all(v.diff(v.discrete==1)==0));
        err=max(err,max(v.maxAbs));nSamples=nSamples+sum(v.frames);
    end
end
assert(err<1e-7 && nSamples==24*3741*60);
r=struct('archivePass',sum(A.recomputed),'newModels',S.count,'blocks',S.blocks,'ports',S.ports,...
    'sampleChecks',nSamples,'maxAbs',err,'discDiff',0,'m2BasePass',sum(P.pass(P.n>0)),...
    'm2TransferPass',sum(X.pass),'mirrorPass',sum(M.pass),'wideBlocked',nnz(X.qualified==0));
disp(r);
end

function checkpairs(P,N)
assert(height(N)==3*height(P) && all(isfinite(N.rate)) && all(isfinite(N.early)));
assert(height(unique(P(:,{'n','id'})))==height(P));
for i=1:height(P)
    z=N(N.id==P.id(i) & N.n==P.n(i),:);
    assert(isequal(z.omega,[-10;0;10]) && all(z.qualified==P.qualified(i)));
    assert(abs(P.zero(i)-z.rate(2))<1e-7 && abs(P.scale(i)-(z.rate(3)-z.rate(1))/20)<1e-9);
    assert(abs(P.earlyZero(i)-z.early(2))<1e-7 && abs(P.earlyScale(i)-(z.early(3)-z.early(1))/20)<1e-9);
    assert(isequal(sum([z.good z.falseStatic z.reverse z.valid z.clips]),...
        [P.good(i) P.falseStatic(i) P.reverse(i) P.valid(i) P.clips(i)]));
end
wide=P.n>0 & ismember(P.id,28:31);
assert(nnz(wide)==8 && all(P.qualified==~wide) && all(P.valid(wide)+P.good(wide)+P.reverse(wide)+P.falseStatic(wide)==0));
ok=P.qualified==1 & abs(P.zero)<=2 & abs(P.scale-1)<=.02 & P.good==3400 & ...
    P.falseStatic+P.reverse+P.clips==0 & P.valid==5100;
assert(all(P.pass==ok));
end
