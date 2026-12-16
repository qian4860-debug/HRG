function report=audit_wa_unified_strict(root,file)
% 第83号统一模型严审。对磁盘 SLX 逐个加载，穿透掩膜和链接，在编译态核验每个端口。
% 按块统计，端口只计数据输入、输出。发现黑盒、复合数据或非标量立即停止。
if nargin<1,root=fileparts(fileparts(mfilename('fullpath')));end
if nargin<2,file=fullfile(root,'tests','strict83.json');end
paths=dir(fullfile(root,'**','*.slx')); assert(~isempty(paths));
orig=path; restore=onCleanup(@()path(orig)); %#ok<NASGU>
for k=1:numel(paths),addpath(paths(k).folder);end
for k=1:numel(paths)
    info(k)=inspect(fullfile(paths(k).folder,paths(k).name)); %#ok<AGROW>
    fprintf('%s: %d blocks / %d ports\n',info(k).name,info(k).blocks,info(k).ports);
end
report=struct('release',version('-release'),'count',numel(info),'blocks',sum([info.blocks]),...
    'ports',sum([info.ports]),'forbidden',0,'matrix_gains',0,'non_scalar',0,'models',info);
if ~isempty(file)
    f=fopen(file,'w','n','UTF-8'); assert(f>=0); guard=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end

function r=inspect(file)
[~,m]=fileparts(file); assert(~bdIsLoaded(m),'请先保存并关闭 %s',m);
load_system(file); shut=onCleanup(@()finishAudit(m)); %#ok<NASGU>
bl=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
types=get_param(bl,'BlockType');
bad={'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','M-S-Function',...
    'FromWorkspace','Mux','Demux','Selector','Concatenate','DiscreteFir','VectorConcatenate',...
    'MatrixConcatenate','Reshape','LookupNDDirect','Goto','From','ModelReference'};
hit=find(ismember(types,bad) | startsWith(types,'Bus') | endsWith(types,'ToBus'),1);
if ~isempty(hit), error('禁用块 %s (%s)',bl{hit},types{hit});end
assert(isempty(find_system(m,'LookUnderMasks','all','FollowLinks','on','SFBlockType','MATLAB Function')));
for k=find(strcmp(types,'Gain'))'
    assert(strcmp(get_param(bl{k},'Multiplication'),'Element-wise(K.*u)'),'矩阵增益 %s',bl{k});
end
feval(m,[],[],[],'compile');
count=0;
for i=1:numel(bl)
    w=get_param(bl{i},'CompiledPortWidths'); t=get_param(bl{i},'CompiledPortDataTypes');
    widths=[w.Inport(:);w.Outport(:)]; dt=[t.Inport(:);t.Outport(:)];
    assert(all(widths==1) && ~any(startsWith(dt,'Bus:')),'非标量 %s',bl{i});
    count=count+numel(widths);
end
assert(count>0);
feval(m,[],[],[],'term');
r=struct('name',m,'blocks',numel(bl),'ports',count,...
    'inputs',numel(find_system(m,'SearchDepth',1,'BlockType','Inport')),...
    'outputs',numel(find_system(m,'SearchDepth',1,'BlockType','Outport')));
end

function finishAudit(m)
% 先退出编译态再关闭本次载入的模型，异常退出也不保留锁定副本。
if ~strcmp(get_param(m,'SimulationStatus'),'stopped'),feval(m,[],[],[],'term');end
close_system(m,0);
end
