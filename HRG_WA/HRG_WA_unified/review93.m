function r=review93(dest)
% Read-only consistency review. Never turn a performance failure into a pass.
if nargin<1,dest=fullfile(fileparts(mfilename('fullpath')),'tests');end
saved=path;guard=onCleanup(@()path(saved));addpath(dest);
get=@(name)readtable(fullfile(dest,[name '.csv']),'VariableNamingRule','preserve','TextType','string');
Q=jsondecode(fileread(fullfile(dest,'strict93.json')));
J=jsondecode(fileread(fullfile(dest,'strictAll93.json')));
assert(Q.count==7 && J.count>=100 && all(ismember({Q.models.name},{J.models.name})));
assert(J.non_scalar+J.forbidden+J.matrix_gains+Q.non_scalar+Q.forbidden+Q.matrix_gains==0);
r.models=Q.count;r.total=J.count;r.checks=0;r.maxAbs=0;r.discreteDiff=0;
A=get('phase93_direct');assert(sum(A.conversions)==175104 && max(A.maxComplexError)<1e-12);
A=get('phase93_witness');assert(height(A)==20 && all(A.discDiff==0 & A.maxCont<1e-7));
B=get('phase93_pair');V=B;
assert(height(B)==12 && height(V)==12 && all(V.discDiff==0 & V.maxCont<1e-7));
D=get('direction93_dynamic');assert(height(D)==234 && all(D.discDiff==0 & D.maxSlowDiff<1e-7));
E=get('direction93_development');assert(height(E)==384 && all(ismember(E.id,49:96)));
r.dac=dac93_review(dest);
pairs=table;events=table;
for n=[200 256]
    k=num2str(n);P=get(['pairs93_' k]);T=get(['traces93_' k]);M=get(['events93_' k]);
    assert(height(P)==40 && height(T)==120 && height(M)==64);
    assert(~any(T.changed) && ~any(M.changed));
    r.maxDirect(1+(n==256))=max([T.direct80;T.direct480;M.direct80;M.direct480]);
    assert(all(T.n==n) && max(T.maxProbeDiff)<1e-7 && all(isfinite(T.rate)));
    for unit=[50 100]
        V=get(sprintf('linked93_%d_%d',n,unit));H=get(sprintf('status93_%d_%d',n,unit));
        assert(height(V)==9*72 && isequal(V.port,repmat((1:72)',9,1)) && all(V.pass==1));
        assert(all(V.frames==3741+10880*(V.id==9)) && all(V.maxAbs<1e-7));
        assert(all(V.diff(V.discrete==1)==0) && all(V.unit==unit & V.n==n));
        assert(~any(H.changed));assert(height(H)==9 && H.scenario(7)=="missing" && H.qualified(7)+H.valid(7)+H.published(7)==0);
        assert(H.scenario(8)=="packet" && H.epoch(8)>=2 && H.endValid(8)==1);
        r.maxAbs=max(r.maxAbs,max(V.maxAbs));r.checks=r.checks+sum(V.frames);
        r.discreteDiff=r.discreteDiff+sum(V.diff(V.discrete==1));
        for g=1:10
            W=P(P.unit==unit & P.g==g,:);
            assert(height(W)==2 && W.seed(1)==W.seed(2));
            assert(isequal(W.ef+W.track,[0;1]) && (W.ef(2)==(g<=6)));
            for j=1:2
                Z=T(T.unit==unit & T.g==g & T.ef==W.ef(j) & T.track==W.track(j),:);
                assert(isequal(Z.omega,[-10;0;10]) && all(Z.seed==W.seed(j)));
                v=Z.rate(2);s=100*((Z.rate(3)-Z.rate(1))/20-1);
                assert(abs(W.zero(j)-v)<1e-7 && abs(W.scalePct(j)-s)<1e-7);
                assert(sum(Z.good)==W.good(j) && sum(Z.fls+Z.rev)==W.fls(j)+W.rev(j));
                num=abs(v)<=2 && abs(s)<=2 && sum(Z.valid)==5100 && sum(Z.clips)==0;
                assert((num && sum(Z.good)==3400 && sum(Z.fls+Z.rev)==0)==W.pass(j));
                assert((num && sum(Z.oldGood)==3400 && sum(Z.oldFls+Z.oldRev)==0)==W.oldPass(j));
            end
        end
    end
    pairs=[pairs;P];events=[events;M]; %#ok<AGROW>
end
for j=0:1
    a=pairs(pairs.g<=6 & pairs.ef==j,:);weak=a.beta==53.4375;
    assert(height(a)==24 && nnz(weak)==12);
    r.blind(j+1)=metrics(a);
    r.weak(j+1)=metrics(a(weak,:));
    r.phase(j+1)=metrics(pairs(pairs.g>=7 & pairs.g<=9 & pairs.track==j,:));
    r.control(j+1)=metrics(pairs(pairs.g==10 & pairs.track==j,:));
    a=events(events.algorithm==92+j,:);
    assert(height(a)==64 && all(a.event==repmat((1:4)',16,1)));
    for i=1:4
        b=a(a.event==i,:);
        r.transient(j+1,i)=struct('meanFirst',mean(b.first_ms),'meanStable50',mean(b.stable50_ms),...
            'meanSettled',mean(b.settle_ms),'wrong',sum(b.opposite+b.falseStop),'lateMiss',sum(1700-b.lateOK));
    end
end
disp(r);disp(r.blind(1));disp(r.blind(2));
end
function a=metrics(z)
a=struct('cases',height(z),'pass',sum(z.pass),'oldPass',sum(z.oldPass),...
    'zeroRMS',sqrt(mean(z.zero.^2)),'scaleRMS',sqrt(mean(z.scalePct.^2)),...
    'motion',sum(z.good),'oldMotion',sum(z.oldGood),'false',sum(z.fls),...
    'reverse',sum(z.rev),'denominator',height(z)*3400);
end
