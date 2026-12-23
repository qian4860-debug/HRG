function r=review89(dest)
% 仅复核已归档证据。验收反例是否重现，不把反例记作整机性能通过。
if nargin<1,dest=fullfile(fileparts(mfilename('fullpath')),'tests');end
get=@(n)readtable(fullfile(dest,[n '.csv']),'VariableNamingRule','preserve','TextType','string');
a=jsondecode(fileread(fullfile(dest,'strict89.json')));
assert(a.count==4 && a.non_scalar+a.matrix_gains+a.forbidden==0 && ...
   isequal(sort([a.models.outputs]),[13 16 28 58]));
K=get('cal89');D=get('probe89_fit');Q=get('probe89_score');R=get('probe89_controls');
assert(height(K)==12 && all(K.ok==1) && height(D)==24 && height(Q)==24 && all(D.ok==1));
assert(all(Q.delay_err==0) && all(K.delayA==5 & K.delayB==5+2*(K.key=="skew")));
assert(max(abs([Q.fc_ppm;Q.g_ppm;Q.tx_ppm]))<1 && max([D.blind1_ppm;D.blind2_ppm])<1);
assert(isequal(R.ok,[1;0;0;0;0;0;1]) && R.g_error_ppm(end)>9900);
T=get('repeat89');assert(all(T.error<=T.tolerance) && height(T)>40);
V=get('compare89');B=get('probe89_ports');L=get('linked89');F=get('frame89');
assert(height(V)==8*28 && max(V.legacy(V.id==1))<1e-12 && height(B)==6*16 && height(L)==11*58);
assert(max(V.maxAbs)<1e-10 && max(B.maxAbs)<1e-10 && max(L.maxAbs)<1e-7);
assert(all([V.maxAbs(V.discrete==1);B.maxAbs(B.discrete==1);L.maxAbs(L.discrete==1)]==0));
assert(height(F)==30 && max(F.native_max_abs)<1e-10 && all(F.delay_frames(F.branch=="H7")==3));
N=get('nav89');P=get('pairs89');M=get('mechanism89');S=get('spectrum89');
assert(isequal(P.id,(1:46)') && height(N)==3*height(P) && height(S)==24 && all(isfinite(N.corrected)));
assert(max(S.error_ppm(ismember(S.id,[13 20])))<1);
for i=1:height(P)
    v=sortrows(N(N.id==i,:),'omega');
    assert(isequal(v.omega,[-10;0;10]) && all(v.arm==P.arm(i)));
    assert(abs(P.zero(i)-v.corrected(2))<1e-7 && abs(P.scale(i)-(v.corrected(3)-v.corrected(1))/20)<1e-7);
    for k={'clips','valid','domain','good','reverse','falseStatic'}
        assert(P.(k{1})(i)==sum(v.(k{1})));
    end
    gate=abs(P.zero(i))<=2 && abs(P.scale(i)-1)<=.02 && P.falseStatic(i)==0 && ...
        P.good(i)==3400 && P.reverse(i)==0 && P.valid(i)==5100 && P.clips(i)==0;
    assert(P.pass(i)==gate);
end
assert(all(P.pass([1 3 13 15 20 25 36 37])) && ~any(P.pass([2 5 6 7 8 11 12 19 21 22 26 38 39])));
assert(height(M)==12 && max(abs(M.residual))<10);
ref=[40 41 1 42:46];joint=[27 28 13 29:33];
r=struct('models',a.count,'blocks',a.blocks,'ports',a.ports,'calibrationRows',height(K),...
    'holdoutMax_ppm',max([D.blind1_ppm;D.blind2_ppm]),'carrierMax',max(V.maxAbs),...
    'linkedMax',max(L.maxAbs),'linkedFrames',sum(L.n)/58,'navDiscreteDifferences',sum(L.neq(L.discrete==1)),...
    'triplets',height(P),'passed',P.id(P.pass==1)','frames',height(N)*3400,...
    'mainZero',P.zero(13),'mainScale',P.scale(13),'skewZero',P.zero(20),'skewScale',P.scale(20),...
    'angleZeroDiffMax',max(abs(P.zero(ref)-P.zero(joint))),'anglePass',sum(P.pass(joint)),...
    'angleGood',sum(P.good(joint)),'angleFalse',sum(P.falseStatic(joint)),...
    'mechanismMax',max(abs(M.residual)),'fullAnglePass',all(P.pass(joint)==1));
disp(r);
end
