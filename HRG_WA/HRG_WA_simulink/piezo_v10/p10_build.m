function mdl=p10_build(p)
% V10 位移域，按原联合离散化结果逐状态连线。ADC 和 DAC 均按 X、Y 分开。
if nargin==0,p=p10_config;end
root=fileparts(mfilename('fullpath'));addpath(root);
mdl=p82_carrier(root,'hrg_wa_v10_piezo',p,[],p,'p10',false);
end
