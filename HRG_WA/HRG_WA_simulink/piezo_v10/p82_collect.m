function out=p82_collect(out)
% 仿真完成后，在评分边界恢复历史表头。每个新日志本身只记录一个标量。
% 不将组合后的数据送回模型。保留逐通道时序及原量化值，供旧版离线报告读取。
names=out.who;
for i=1:numel(names)
    key=regexp(names{i},'^((?:p10[123]?|e)_[a-z]+)_01$','tokens','once');
    if isempty(key), continue; end
    group=key{1}; v=out.get([group '_01']); t=v.Time; data=v.Data(:);
    for j=2:40
        nm=sprintf('%s_%02d',group,j);
        if ~ismember(nm,names),break;end
        a=out.get(nm);assert(isequal(a.Time,t),'不同步的标量日志');
        data(:,j)=a.Data(:);
    end
    out.(group)=timeseries(data,t);
end
end
