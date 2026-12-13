function mdl=p103_build(p,c,bench)
% 五个物理分区保留同拍联合 ZOH，每个状态与每个端口皆为单独标量。
root=p103_setup;
if nargin<1,p=pcn_config;end
if nargin<2,c=pcn_calibration;end
if nargin<3,bench=false;end
pcn_validate(p,c);
if bench,mdl='hrg_wa_v10_2_cn_port_bench';else,mdl='hrg_wa_v10_2_cn_modular';end
mdl=p82_carrier(root,mdl,p,c,p,'p103',bench);
end
