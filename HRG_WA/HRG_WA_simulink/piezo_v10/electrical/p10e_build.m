function mdl=p10e_build(p)
% 纯电荷域验证。电荷、运动电流及驱动/检测电压独立递推。
root=fileparts(mfilename('fullpath'));addpath(root,fileparts(root));
mdl=p82_carrier(root,'hrg_v10_electrical_only',p,[],p,'e',false);
end
