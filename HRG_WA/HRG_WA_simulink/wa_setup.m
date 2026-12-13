function p=wa_setup(p)
% 只更新已加载包络模型的具名标量。默认参数随文件保存，不覆盖用户 base 工作区。
root=fileparts(mfilename('fullpath')); run(fullfile(root,'startup.m'));
if nargin<1, p=wa_parameters(); end
wa_validate_parameters(p);
if bdIsLoaded('hrg_wa_envelope')
    ws=get_param('hrg_wa_envelope','ModelWorkspace'); v=wa_values(p);
    for key=fieldnames(v)', assignin(ws,key{1},v.(key{1})); end
end
end
