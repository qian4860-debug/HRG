function out=demo84(withNative,project)
% 无需缓存的第84号示例。执行 demo84 同时运行 MATLAB 与 SLX，demo84(false) 只跑 MATLAB。
root=fileparts(mfilename('fullpath'));
if nargin<1,withNative=true;end
if nargin<2,project=fileparts(root);end
old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
for folder={'Parameter','readout','fixtures','tests'},addpath(fullfile(root,folder{1}));end
p=wa84_params();p.origin=137;
[s,k]=analytic84(project,p);
a=run84_case(s,p);off=p;off.useCommon=0;b=run84_case(s,off);
ix=k([4 8 12 16 17 18]);
assert(isequal(a.code(ix(1:3)),[1;-1;-1]) && ~any(b.code(ix(1:3))));
assert(isequal(double(a.allowed(ix(4:6))),[0;0;1]) && a.restored(ix(6)));
assert(a.epoch(end)>1 && a.angleValid(end));
if withNative
    r=run84_case(s,p,'native');
    for f=fieldnames(a)',name=f{1};assert(max(abs(double(a.(name))-r.(name)))<1e-7,name);end
end
out=table(ix-1,s.fRef(ix),s.common_mHz(ix),a.evidence(ix),b.code(ix),a.code(ix),a.allowed(ix),...
    a.cleanAnchor(ix),a.epoch(ix),'VariableNames',{'tick','fRef','common','evidence','withoutCM',...
    'withCM','allow','cleanAnchor','epoch'});
disp(out);
end
