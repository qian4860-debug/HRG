function build86_bound(project)
% 从磁盘 84C 提取原生控制器，保持原图不动。1 帧 = 1/1700 s。
folder=fileparts(mfilename('fullpath'));
if nargin<1,project=fileparts(fileparts(folder));end
name='WA_Guard_Nav86U';dest=fullfile(folder,[name '.slx']);
assert(~bdIsLoaded(name),'请先保存并关闭 86U 模型');
copyfile(fullfile(project,'HRG_WA_unified','readout','WA_Guard_Nav84C.slx'),dest);
load_system(dest);close=onCleanup(@()close_system(name,0)); %#ok<NASGU>
attach86_bound(name,1);
set_param(name,'Description','第86号。1帧=1/1700 s。共模和旁证均以 mHz 为单位。U<0 无有效证据。读出使用第84C角域与标定。');
set_param(name,'SimulationCommand','update');save_system(name);
end
