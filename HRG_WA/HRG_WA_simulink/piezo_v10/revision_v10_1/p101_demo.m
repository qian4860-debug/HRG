function out=p101_demo(p,c,plant_p)
% 标量接线的日志只在仿真完成后重新整理，用于原有报告和逐通道比对。
% Open persistent observers; simulation completion does not close the windows.
root=fileparts(mfilename('fullpath'));addpath(root,fileparts(root));
if nargin<1,p=p101_config;end;if nargin<2,c=p101_calibration;end;if nargin<3,plant_p=p;end;mdl='hrg_wa_v10_1_piezo';
p101_validate(p,c);p101_validate(plant_p);
path=fullfile(root,'models',[mdl '.slx']);
if ~exist(path,'file'),p101_build(p,c,plant_p);else,load_system(path);end
mw=get_param(mdl,'ModelWorkspace');assignin(mw,'p',p);assignin(mw,'c',c);assignin(mw,'plant_p',plant_p);
[Ad,Bd,x0]=p101_plant(plant_p);assignin(mw,'Ad',Ad);assignin(mw,'Bd',Bd);assignin(mw,'x0',x0);
open_system(mdl);open_system([mdl '/Digital_Control_and_DAC/Scope_IQ']);open_system([mdl '/Piezo_Head_and_Circuits/Scope_Driver_V']);
out=p82_collect(sim(mdl,'StopTime',num2str(p.duration)));
% Deliberately leave model/Scope tabs open. No save over accepted SLX.
end
