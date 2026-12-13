function shape82(source,output,indices)
% 批处理仅读取现有模型的编译端口尺寸及参数形状，避免从名字猜测信号宽度。
% 需在独立 MATLAB 进程中运行，以避免同名模型冲突。
names=readlines(fullfile(fileparts(mfilename('fullpath')),'models82.lst'),'EmptyLineRule','skip');
if nargin<3,indices=1:numel(names);end
if ~isfolder(output),mkdir(output);end
for i=indices
    path=char(fullfile(source,names(i)));
    [~,m]=fileparts(path); disp(sprintf('%d %s',i,m));
    try
        collect(path,m,fullfile(output,[m '.json']));
    catch err
        disp(getReport(err,'extended','hyperlinks','off'));
        fid=fopen(fullfile(output,[m '.error']),'w','n','UTF-8'); fprintf(fid,'%s',getReport(err,'extended','hyperlinks','off')); fclose(fid);
    end
end
end

function collect(path,m,dest)
load_system(path);
unload=onCleanup(@()close_system(m,0));
bl=find_system(m,'LookUnderMasks','all','FollowLinks','off','Type','Block');
feval(m,[],[],[],'compile');
release=onCleanup(@()feval(m,[],[],[],'term'));
b=struct();
for i=1:numel(bl)
    p=bl{i};
    id=get_param(p,'SID');
    w=get_param(p,'CompiledPortWidths');
    z=struct('I',w.Inport,'O',w.Outport);
    switch get_param(p,'BlockType')
        case 'Gain',field='Gain';
        case 'Constant',field='Value';
        case {'UnitDelay','Delay'}, field='InitialCondition';
        otherwise,field='';
    end
    if ~isempty(field)
        try
            expr=get_param(p,field);
            data=slResolve(expr,p);
            z.d=size(data);
            if isequal(field,'Gain') && numel(data)>1
                z.nonzero=nnz(data);
            end
        catch
            z.bad=field;
        end
    end
    b.(['s' id])=z;
end
clear release
fid=fopen(dest,'w','n','UTF-8'); assert(fid>0); fprintf(fid,'%s\n',jsonencode(b)); fclose(fid);
end
