function out=wl82_sim(varargin)
% 标量端口独立运行。只在求解结束后，为使用旧列号的绘图和评分器生成离线列视图。
out=sim(varargin{:});keys=who(out);
for k=1:numel(keys)
    field=regexp(keys{k},'^(.+)__01$','tokens','once');
    if isempty(field),continue;end
    name=field{1};
    taps=sort(keys(~cellfun('isempty',regexp(keys,['^' name '__\d\d$'],'once'))));
    columns=cell(1,numel(taps));
    for j=1:numel(taps)
        assert(strcmp(taps{j},sprintf('%s__%02d',name,j)),'日志缺列 %s',name);
        x=out.get(taps{j});
        if isa(x,'timeseries')
            if j==1,t=x.Time;else,assert(isequal(t,x.Time),'日志时间轴不同 %s',name);end
            columns{j}=x.Data(:);
        else
            assert(isnumeric(x)||islogical(x));columns{j}=x(:);
        end
    end
    data=cat(2,columns{:});
    if isa(x,'timeseries'), data=timeseries(data,t,'Name',name);end
    out.(name)=data;
end
end
