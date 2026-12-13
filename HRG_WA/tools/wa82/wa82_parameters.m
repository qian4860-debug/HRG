function target=wa82_parameters(model,folder,values)
% 参数化与另存标量原图。没有旧版回退路径。处于编辑状态的模型不自动关闭。
if nargin<3,values=struct();end
source=wa82_source(model);target=fullfile(folder,[model '.slx']);
assert(~bdIsLoaded(model),'请先保存并关闭同名模型 %s。',model);
if ~isfolder(folder),mkdir(folder);end
[tf,attr]=fileattrib(target);
if tf && ~strcmpi(attr.Name,source)
    % 更新已有目标时保留用户的图形布局与局部编辑。
    source=attr.Name;
end
load_system(source);guard=onCleanup(@()close_system(model,0)); %#ok<NASGU>
bl=find_system(model,'LookUnderMasks','all','FollowLinks','on','Type','Block');
types=get_param(bl,'BlockType');
assert(~any(ismember(types,{'BusCreator','BusSelector','BusAssignment','Mux','Demux', ...
    'Selector','Concatenate','Reshape','MATLABFcn','MATLABSystem','S-Function'})), ...
    '目标 %s 含旧式信号打包或外部执行块。请先恢复本版本标量原图。',source);
ws=get_param(model,'ModelWorkspace'); fields=fieldnames(values);changed=false;
for k=1:numel(fields)
    key=fields{k};
    if ~ws.hasVariable(key)||~isequaln(ws.getVariable(key),values.(key))
        ws.assignin(key,values.(key));changed=true;
    end
end
if changed
    set_param(model,'SimulationCommand','update');
    save_system(model,target);
elseif ~tf
    [ok,msg]=copyfile(source,target);assert(ok,msg);
end
end
