function mdl=p101_build(p,c,plant_p)
% 标量载波闭环。真实表头参数与控制校准参数分别进入建模和控制模块。
root=fileparts(mfilename('fullpath'));addpath(root,fileparts(root));
if nargin<1,p=p101_config;end
if nargin<2,c=p101_calibration;end
if nargin<3,plant_p=p;end
p101_validate(p,c);p101_validate(plant_p);assert(p.Ts==plant_p.Ts);
assert(abs(p.Tc/p.Ts-round(p.Tc/p.Ts))<1e-10);
mdl=p82_carrier(root,'hrg_wa_v10_1_piezo',p,c,plant_p,'p101',false);
end
