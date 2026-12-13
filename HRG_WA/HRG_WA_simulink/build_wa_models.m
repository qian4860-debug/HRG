function build_wa_models()
% 第 82 号。主包络和载波均以独立的实标量端口表示，模型参数随 SLX 保存。
root=fileparts(mfilename('fullpath')); run(fullfile(root,'startup.m'));
p=wa_parameters(); build_envelope82(root,p);
build_wa_carrier(root,p);
end
