function result=review8788(folder)
% 快速复核。先校验数据边界，再独立汇报技术条件，不把检测到失败反例当作性能达标。
if nargin<1,folder=fullfile(fileparts(mfilename('fullpath')),'tests');end
root=fileparts(mfilename('fullpath'));saved=path;restore=onCleanup(@()path(saved));
addpath(fullfile(root,'tests'),fullfile(root,'Parameter'));
get=@(n)jsondecode(fileread(fullfile(folder,[n '.json'])));
tab=@(n)readtable(fullfile(folder,[n '.csv']),'VariableNamingRule','preserve');
a=get('strict8788');q=get('compare8788');w=get('settling88_check');k=get('rank87');r=get('ports8788');
assert(a.count==9 && a.forbidden+a.matrix_gains+a.non_scalar==0);
assert(w.ticks==768000 && w.adc_clip_valid_different==0 && w.projection_all_ticks_max_V<1e-10);
assert(k.orderCount==24 && k.affineFull==16 && k.axisUnknownPeak_urad>1000);
assert(r.symKernelMaxAbs<1e-12 && q.discrete==0 && q.mirror<1e-12 && q.negative==0);
C=tab('cases8788');N=tab('nav8788');P=tab('pairs8788');H=tab('harmonics8788');V=tab('compare8788');
assert(height(V)==8*4*28 && q.frames==8*3*40 && nnz(N.id<120)==3*height(P) && nnz(N.id>=120)==13);
assert(max(V.maximum)<=q.max+1e-18 && all(isfinite(C.peak_urad)));
assert(q.pass && q.max<1e-10 && nnz(V.neq(V.discrete==1))==0);
assert(height(C)==645 && height(H)==36 && height(P)==45);
assert(isequal(sortrows(C{C.frames==3400,{'arch','id'}}),sortrows(N{:,{'arch','id'}})));
for j=1:8
    [~,~,name,shared]=case8788(j,0);assert(ismember(name,{a.models.name}));
    c=C(C.arch==j,:);assert(isequal(sort(c.id),sort(ids8788(j))'));
    if shared,assert(all(c.swap==0 & c.role==0));end
    if j==3,assert(all(c.role==0));end
end
for i=1:height(P)
    z=N(N.arch==P.arch(i) & N.code==P.code(i),:);z=sortrows(z,'omega');
    assert(isequal(z.omega,[-10;0;10]) && abs((z.corrected(3)-z.corrected(1))/20-P.scale(i))<1e-8);
    assert(P.good(i)+P.reverse(i)<=3400 && sum(z.valid)==P.angleFrames(i));
    assert(sum(z.good)==P.good(i) && sum(z.reverse)==P.reverse(i) && sum(z.falseStatic)==P.("false")(i));
    assert(sum(z.clips)==P.clips(i) && abs(z.corrected(2)-P.zero(i))<1e-9);
end
% 合同指标按相同工况检查。不把方向完全拒发记作零反向达标。
assert(all(P.scalePass==(abs(P.scale-1)<=.02)));
result=struct('cases',height(C),'frames',sum(C.frames),'fastSteps',sum(C.frames)*3200,...
    'matchedFrames',q.frames,'mirrored',q.mirror,'maxAbs',q.max,'matchPass',q.pass,...
    'nativeBlocks',a.blocks,'nativePorts',a.ports,'groups',height(P));
result.scaleOnly=nnz(P.scalePass);
result.noDirection=nnz(P.good+P.reverse==0);
result.scaleAndSomeDirection=nnz(P.scalePass & P.("false")==0 & P.reverse==0 & P.good>0 & P.clips==0);
result.directionAndScale=nnz(P.scalePass & P.("false")==0 & P.reverse==0 & P.good==3400 & ...
    P.clips==0 & P.angleFrames==5100);
% 定量检验电子链消融与完整失配。低于1微弧度的参考谐波仅给原数值。
harm={};
for j=1:8
    for pair=[7 1 1;8 5 6]
        z=H(H.arch==j & H.code==pair(1),:);y=H(H.arch==j & H.code==pair(2),:);
        if isempty(z) || isempty(y),continue;end
        r4=z.H4/y.H4;r8=z.H8/y.H8;
        if z.H4<1,r4=NaN;end
        if z.H8<1,r8=NaN;end
        harm{end+1}=struct('arch',j,'before',pair(1),'after',pair(2),'ratio4',r4,'ratio8',r8,...
            'valid',z.clips+y.clips==0,'pass',r4>=50 && r8>=10 && z.clips+y.clips==0); %#ok<AGROW>
    end
end
result.harmonics=[harm{:}];
fprintf('Closed-loop runs %d, frames %d, carrier ticks %.0f. Match pass %d. Fully published scale groups %d/%d.\n',...
    result.cases,result.frames,result.fastSteps,result.matchPass,result.directionAndScale,result.groups);
end
