function wl82_finalize(m)
% V2 至 V9 的旧构造步骤仅在内存中描述计算关系。取得真实编译尺寸后再展开。
% 私有中间件只进入系统临时目录，任何公开的生成器返回和模型保存均为逐路接口。
here=fileparts(mfilename('fullpath')); tool=fullfile(here,'tools','level82','level82.py');
python=getenv('WA_PYTHON');
if isempty(python)
    python=fullfile(getenv('USERPROFILE'),'.cache','codex-runtimes','codex-primary-runtime','dependencies','python','python.exe');
    if ~isfile(python),python='python';end
end
tmp=tempname;mkdir(tmp);mkdir(fullfile(tmp,'export'));
raw=fullfile(tmp,[m '.slx']); dest=fullfile(tmp,'export',[m '.slx']); shape=fullfile(tmp,'shape.json');
wl82_shape(m,shape);
save_system(m,raw);
[rc,log]=system(sprintf('"%s" -B "%s" "%s" "%s" "%s"',python,tool,raw,dest,shape));
assert(rc==0 && isfile(dest),'逐路展开失败，请检查 WA_PYTHON 和形状表。%s',log);
close_system(m,0);
% 两个文件均在本次 tempname 新建的私有目录，转换后不保留旧接口模型。
delete(raw); delete(shape);
load_system(dest);
assert(isempty(find_system(m,'RegExp','on','BlockType','^(Mux|Demux|BusCreator|BusSelector|BusAssignment|MATLABFcn|Selector)$')));
wl82_layout(m);set_param(m,'SimulationCommand','update');
end
