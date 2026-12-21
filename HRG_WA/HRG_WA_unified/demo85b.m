function T=demo85b(mode,id)
% 原生整机快速复验。模式1/2/3依次为连续、分时非复用、分时复用。试验号见 tests/case85b。
% 默认复现上版45度残余振动的静止反例。18和19在不同位置注入共模冻结。
if nargin<1,mode=3;end
if nargin<2,id=8;end
assert(isscalar(mode) && ismember(mode,1:3) && isscalar(id) && ismember(id,[4:12 15:21 31:34]));
root=fileparts(mfilename('fullpath'));old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
for f={'Parameter','tests','sense','Heading','final','readout','AFE_ADC'},addpath(fullfile(root,f{1}));end
cache=tempname;mkdir(cache);sweep85b(cache,mode,id,true);
file=fullfile(cache,sprintf('Nav_m%d_%02d.mat',mode,id));
a=load(file,'r');r=a.r;delete(file);rmdir(cache);
T=table(r.t,r.corrAng,r.anglePublished,r.angleValid,r.epoch,r.directionPublished,r.domain,r.gain,...
    r.common,r.accepted,r.probeCode,r.cmHealthy,r.cmReason,...
    'VariableNames',{'seconds','diagnostic_rad','relative_rad','angleValid','epoch','direction','domain',...
    'cvRatio','common_mHz','packet','probeCode','cmHealthy','cmReason'});
T(1,:)=[];q=T.seconds>1;b=polyfit(T.seconds(q),T.diagnostic_rad(q),1);
fprintf('Mode %d / case %d, final second %.4f urad/s, published angles %d/1700, directions %d/1700.\n',...
    mode,id,b(1)*1e6,nnz(T.angleValid(q)),nnz(T.direction(q)));
disp(T(T.packet==1,{'seconds','common_mHz','probeCode','cmHealthy','cmReason'}))
end
