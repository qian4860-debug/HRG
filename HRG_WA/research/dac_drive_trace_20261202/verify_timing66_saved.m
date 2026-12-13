function verify_timing66_saved(folder)
% 直接重开已保存的 .slx，短跑默认工况的前九帧，并与完整闭环归档中的前八个驱动窗比较。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
name='hrg_dac_drive_trace_native';assert(~bdIsLoaded(name),'请先保存并关闭同名模型。');
load_system(fullfile(folder,[name '.slx']));guard=onCleanup(@()close_system(name,0)); %#ok<NASGU>
c=getVariable(get_param(name,'ModelWorkspace'),'c');
assert(c.p.dac_bits==14 && c.probeFrames==8);
in=Simulink.SimulationInput(name);in=in.setModelParameter('StopTime',num2str(9*c.frame*c.Ts,17));
out=wa82_sim(in);d=out.driveTrace66;
j=jsondecode(fileread(fullfile(folder,'timing66_native.json')));
ref=j.rows([j.rows.dac_bits]==14 & [j.rows.beta_deg]==32.578125);
assert(isscalar(ref) && size(d,1)==c.n*8 && size(d,2)==7);
assert(isequal(round(d(:,1)/c.Ts),j.drive_ticks0) && max(abs(d(:,2:3)-ref.cmd_V),[],'all')<1e-12);
assert(isequal(d(:,4:5),ref.applied_V) && max(abs(d(:,6:7)-ref.error_V),[],'all')<1e-12);
assert(~any(out.clipTicks));
fprintf('Saved model: %d two-axis drive ticks matched the archived native trace.\n',size(d,1));
end
