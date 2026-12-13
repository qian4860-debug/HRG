function [out,report]=sn_demo()
% 标量接线的日志只在仿真完成后重新整理，用于原有报告和逐通道比对。
root=sn_setup;mdl='hrg_wa_noise_research';load_system(fullfile(root,'models',[mdl '.slx']));p=evalin(get_param(mdl,'ModelWorkspace'),'p');open_system(mdl);open_system([mdl '/Digital_Control_and_DAC/Quality_Monitor']);out=p82_collect(sim(mdl));report=sn_report(out,p,true,'interactive');
end
