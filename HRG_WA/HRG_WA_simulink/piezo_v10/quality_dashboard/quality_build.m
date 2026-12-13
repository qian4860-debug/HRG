function mdl=quality_build()
% 质量观察接收控制器各个独立诊断量，不反馈到 ADC 或机械状态。
root=quality_setup;p=pcn_config;c=pcn_calibration;
mdl=p82_carrier(root,'hrg_wa_quality_monitor',p,c,p,'quality',false);
end
