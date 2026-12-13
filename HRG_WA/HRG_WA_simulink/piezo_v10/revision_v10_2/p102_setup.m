function root=p102_setup()
% 引入标量物理分区与离线评分公共函数。
root=fileparts(mfilename('fullpath'));addpath(root,fileparts(root));addpath(fullfile(fileparts(root),'revision_v10_1'));
end
