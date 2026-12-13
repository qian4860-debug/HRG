function verify_timing62_saved(project)
% 在交付目录直接打开保存的模型，检查缺省弱速激励、窗口首次有效和两个独立方向出口。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
folder=fullfile(project,'research','matched_direction_windows_20261130');addpath(folder);
m='hrg_matched_direction_windows_native';assert(~bdIsLoaded(m),'请先保存并关闭同名模型。');load_system(fullfile(folder,[m '.slx']));
guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
c=getVariable(get_param(m,'ModelWorkspace'),'c');assert(isequal(c.windowFrames,[136 408 816]));
i=Simulink.SimulationInput(m);i=i.setModelParameter('StopTime','0.52');o=wa82_sim(i);
log=o.direction62;old=o.causalScore;r=[old(:,[3 5]) log(:,3)];ok=logical([old(:,[4 6]) log(:,4)]);
[v,d]=timing62_release(r,ok,c.dirD,c.dirZ);
assert(isequaln(log,[v isfinite(v) r(:,3) ok(:,3) d]) && size(log,1)>816);
assert(find(ok(:,1),1)==136 && find(ok(:,2),1)==408 && find(ok(:,3),1)==816 && ~any(o.clipTicks));
% 读取第61号冻结的旧角度轨迹，在默认双窗入口和扩展的三窗入口分别复算前两列。
prior=fullfile(project,'research','direction_status_blind_20261130');
addpath(fullfile(project,'research','causal_rate_windows_20261128'));archive=jsondecode(fileread(fullfile(prior,'timing61_calibration.json')));
row=archive.rows(1);dt=c.Ts*c.frame;t=archive.time_s(:);
[legacy,oldOK]=timing59_rates(t,row.angle_rad,logical(row.valid),dt);
[new,newOK]=timing59_rates(t,row.angle_rad,logical(row.valid),dt,[.08 .24 .48]);
assert(isequaln(legacy,new(:,1:2)) && isequal(oldOK,newOK(:,1:2)));
expected=row.rates_mrad_s;assert(isequal(isfinite(expected),oldOK));delta=max(abs(expected(oldOK)-legacy(oldOK)));
assert(delta<1e-12);fprintf('Saved model %d frames; window starts 136/408/816; legacy max delta %.3g mrad/s.\n',size(r,1),delta);
end
