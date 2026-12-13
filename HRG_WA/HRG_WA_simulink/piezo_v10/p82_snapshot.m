function p82_snapshot(old,dest)
% 对迁移前处于独立目录的 11 个旧模型做短时域基线，原目录只读，输出仅作离线比对。
% old 使用旧版 piezo_v10 路径，dest 使用单独的缓存目录。请在独立 MATLAB 进程运行。
assert(~strcmpi(old,fileparts(mfilename('fullpath'))),'请提供迁移前的独立快照');
prior=path; cleanupPath=onCleanup(@()path(prior));
if ~isfolder(dest), mkdir(dest); end
subs={'','revision_v10_1','revision_v10_2','revision_v10_2_cn','electrical',...
    'quality_dashboard','nonideal_validation','compensation_research','noise_research'};
for i=1:numel(subs)
    item=fullfile(old,subs{i}); addpath(item);
    if isfolder(fullfile(item,'models')), addpath(fullfile(item,'models')); end
end
for i=1:numel(subs)
    files=dir(fullfile(old,subs{i},'models','*.slx'));
    for j=1:numel(files)
        [~,m]=fileparts(files(j).name);
        if endsWith(m,'_modules'), continue; end
        assert(~bdIsLoaded(m),'请先关闭同名模型');
        load_system(fullfile(files(j).folder,files(j).name));
        context=onCleanup(@()close_system(m,0));
        mw=get_param(m,'ModelWorkspace'); p=getVariable(mw,'p'); c=[]; plant_p=p;
        if hasVariable(mw,'c'), c=getVariable(mw,'c'); end
        if hasVariable(mw,'plant_p'), plant_p=getVariable(mw,'plant_p'); end
        if endsWith(m,'low_rate'), ts=p.envTs; else, ts=p.Ts; end
        n=240; stop=num2str(n*ts,17);
        o=sim(m,'StopTime',stop); tr=struct;
        names=o.who;
        for k=1:numel(names)
            key=names{k}; v=o.get(key);
            if isa(v,'timeseries'), tr.(key)=v.Data; end
        end
        assert(~isempty(fieldnames(tr)),'没有旧波形');
        Ad=[]; Bd=[]; x0=[];
        if ~endsWith(m,'low_rate')
            Ad=getVariable(mw,'Ad'); Bd=getVariable(mw,'Bd'); x0=getVariable(mw,'x0');
        end
        save(fullfile(dest,[m '.mat']),'tr','stop','p','c','plant_p','Ad','Bd','x0');
        fprintf('snap %s %s\n',m,strjoin(fieldnames(tr),','));
        clear context
    end
end
end
