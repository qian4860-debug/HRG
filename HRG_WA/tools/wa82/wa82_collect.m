function out=wa82_collect(out)
% 仅在仿真结束后，按照 __01、__02 ... 还原历史评分表。标量日志仍独立保留。
% 输出中的每个旧表字段仅供离线验收读取，绝不反馈到运行模型。
keys=out.who;
for i=1:numel(keys)
    match=regexp(keys{i},'^(.+)__01$','tokens','once');
    if isempty(match),continue;end
    field=match{1};
    pick=sort(keys(~cellfun('isempty',regexp(keys,['^' field '__\d\d$'],'once'))));
    vals=cell(1,numel(pick));
    for j=1:numel(pick)
        assert(strcmp(pick{j},sprintf('%s__%02d',field,j)),'标量日志序号不连续');
        vals{j}=out.get(pick{j});
        assert(isnumeric(vals{j}) || islogical(vals{j}),'评分表要求数组日志');
        vals{j}=vals{j}(:);
    end
    out.(field)=cat(2,vals{:});
end
% SDI 同样保留独立的实测通道。仅为原来的双轴绘图、计分脚本追加离线列视图。
if ~ismember('logsout',keys),return;end
ds=out.logsout;if ~isa(ds,'Simulink.SimulationData.Dataset'),return;end
names=ds.getElementNames();
for i=1:numel(names)
    match=regexp(names{i},'^(.+)__01$','tokens','once');
    if isempty(match)||any(strcmp(names,match{1})),continue;end
    field=match{1};
    pick=sort(names(~cellfun('isempty',regexp(names,['^' field '__\d\d$'],'once'))));
    vals=cell(1,numel(pick));
    for j=1:numel(pick)
        assert(strcmp(pick{j},sprintf('%s__%02d',field,j)),'SDI 序号不连续');
        v=ds.getElement(pick{j}).Values;
        if j==1,t=v.Time;else,assert(isequal(t,v.Time),'SDI 时间戳不一致');end
        vals{j}=v.Data(:);
    end
    if isempty(t),continue;end
    view=Simulink.SimulationData.Signal;
    view.Name=field;view.Values=timeseries(cat(2,vals{:}),t);
    ds=ds.addElement(view);
end
out.logsout=ds;
end
