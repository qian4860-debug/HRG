function refresh82(root,ids)
% 在迁移副本里用 MATLAB 保存标量图，刷新模型缩略图和与模型同名的预览。
here=fileparts(mfilename('fullpath'));paths=readlines(fullfile(here,'models82.lst'),'EmptyLineRule','skip');
if nargin<2,ids=1:numel(paths);end
addpath(root); for n={'layered','literature_v7','literature_v8_research','literature_zotero_research','identifiability_v9'}
    addpath(fullfile(root,n{1}));
end
for i=ids
    f=char(fullfile(root,paths(i)));[folder,m]=fileparts(f);load_system(f);
    done=onCleanup(@()close_system(m,0));
    wl82_layout(m);set_param(m,'SimulationCommand','update');save_system(m,f);
    print(['-s' m],'-dpng','-r72',fullfile(folder,[m '.png']));
    fprintf('%d %s OK\n',i,m);clear done
end
end
