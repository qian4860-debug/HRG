function wl82_shape(m,dest)
% 仅在编译态读取尺寸及静态系数的形状，捕获同名不同配置模型的真实连线。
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
