function T=demo85(mode)
% 无缓存直接运行载波全图与第84C读出。默认复用，1/2/3 为连续/分时分离/分时复用。
% 仅在两秒标称工况演示。direction 为 0 时不得当作有效方向，angleValid=0 不能拼接相对角。
if nargin<1,mode=3;end
validateattributes(mode,{'numeric'},{'integer','scalar','>=',1,'<=',3});
root=fileparts(mfilename('fullpath'));old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
for f={'Parameter','tests','sense','Heading','final'},addpath(fullfile(root,f{1}));end
names={'WA85_Nav_Continuous','WA85_Nav_TDM_NonMux','WA85_Nav_TDM_Mux'};
name=names{mode};file=fullfile(root,'final',[name '.slx']);
if ~bdIsLoaded(name)
    load_system(file);done=onCleanup(@()close_system(name,0)); %#ok<NASGU>
else
    assert(strcmpi(file,get_param(name,'FileName')) && strcmp(get_param(name,'Dirty'),'off'),'请先保存或关闭已修改的同名模型。');
end
p=carrier85_params();p.frames=3400;
in=input85(name,p,mode);in=in.setModelParameter('SimulationMode','accelerator');out=sim(in);y=out.yout;
assert(y.numElements==24);keys=strsplit('E S3 az phi2 lead clips temp df ready corrAng rate80 rate480 refUse angleValid dirValid epoch anglePublished directionPublished accepted code angleBound blank cmHealthy cmReason');
t=y{1}.Values.Time(:);T=table(t,'VariableNames',{'time_s'});
for j=1:24,T.(keys{j})=double(y{j}.Values.Data(:));end
T=T(2:end,:);assert(height(T)==3400 && all(isfinite(T.E)));
k=T.time_s>1;a=polyfit(T.time_s(k),T.corrAng(k),1);
fprintf('Mode %d, last second: %.4f urad/s, direction +/0/- = %d / %d / %d, angle valid %d/1700.\n',...
    mode,a(1)*1e6,nnz(T.directionPublished(k)>0),nnz(T.directionPublished(k)==0),nnz(T.directionPublished(k)<0),nnz(T.angleValid(k)));
end
