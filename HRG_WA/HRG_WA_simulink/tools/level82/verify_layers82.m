function results=verify_layers82(root,outdir,mode,ids)
% 对两份独立文件树分别运行。旧波形仅供离线比较，不向新模型注入旧输出。
here=fileparts(mfilename('fullpath'));
names=readlines(fullfile(here,'models82.lst'),'EmptyLineRule','skip');
if nargin<4, ids=1:numel(names);end
if ~isfolder(outdir),mkdir(outdir);end
addpath(root);
for n={'layered','literature_v7','literature_v8_research','literature_zotero_research','identifiability_v9'}
    addpath(fullfile(root,n{1}));
end
warning('off','all');results=struct;
for id=ids
    f=char(fullfile(root,names(id))); [~,m]=fileparts(f); base=fullfile(outdir,[m '.mat']);
    try
        load_system(f);
        if strcmp(mode,'old')
            logs=record(m);save(base,'logs');fprintf('%d BASE %s\n',id,m);
        else
            a=audit(m); signal=record(m);
            ref=load(base); ref=ref.logs; a.max_scaled_error=0;a.max_abs_error=0;
            a.samples=0; a.channels=0;
            for key=fieldnames(ref)'
                n=key{1}; v=ref.(n);
                if isfield(signal,n)
                    z=signal.(n);
                else
                    z=[];
                    for j=1:size(v,2)
                        z(:,j)=signal.(sprintf('%s__%02d',n,j));
                    end
                end
                assert(isequal(size(z),size(v)) && isequal(isfinite(z),isfinite(v)),'无效值掩码或维度不符 %s',n);
                a.channels=a.channels+size(v,2); a.samples=a.samples+numel(v);
                e=abs(double(z)-double(v));e(~isfinite(e))=0;
                a.max_abs_error=max([0;a.max_abs_error;e(:)]);
                delta=max([0;e(:)./(1+abs(double(v(:))))]);
                if delta>a.max_scaled_error, a.worst=n; a.max_scaled_error=delta;end
            end
            a.passed=a.max_scaled_error<1e-7 && a.channels>0;
            results.(m)=a;
            fprintf('%d OK %s %d ports, %d samples %.4g\n',id,m,a.ports,a.samples,a.max_scaled_error);
        end
    catch err
        desc=getReport(err,'extended','hyperlinks','off');fprintf('FAIL %d %s %s\n',id,m,err.message);
        fid=fopen(fullfile(outdir,[m '_' mode '.err']),'w','n','UTF-8');fprintf(fid,'%s',desc);fclose(fid);
    end
    if bdIsLoaded(m),close_system(m,0);end
end
if ~strcmp(mode,'old')
    fid=fopen(fullfile(outdir,[mode '.json']),'w','n','UTF-8');fprintf(fid,'%s\n',jsonencode(results,'PrettyPrint',true));fclose(fid);
end
end
function logs=record(m)
% 载波测试选短区间。包络使用多个控制更新点。
stop='0.0001'; if contains(m,'envelope'),stop='0.01';end
o=sim(m,'StopTime',stop);
b=find_system(m,'BlockType','ToWorkspace'); logs=struct;
for k=1:numel(b)
    key=get_param(b{k},'VariableName'); x=o.get(key);
    if isa(x,'timeseries'), a=x.Data;t=x.Time; a=reshape(a,numel(t),[]);
    elseif isstruct(x), a=x.signals.values;
    else,a=x;end
    logs.(key)=a;
end
end
function out=audit(m)
bl=find_system(m,'Type','Block');
feval(m,[],[],[],'compile'); release=onCleanup(@()feval(m,[],[],[],'term'));
out.blocks=numel(bl);out.ports=0;out.legacy_level2=0;
for k=1:numel(bl)
    w=get_param(bl{k},'CompiledPortWidths'); p=[w.Inport(:);w.Outport(:)];
    assert(all(p==1),'向量端口 %s',bl{k});
    out.ports=out.ports+numel(p);
    kind=get_param(bl{k},'BlockType');
    assert(~ismember(kind,{'Mux','Demux','BusCreator','BusSelector','Selector','MATLABFcn'}));
    out.legacy_level2=out.legacy_level2+strcmp(kind,'M-S-Function');
end
end
