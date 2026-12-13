function verify_timing67_saved(folder)
% 从已保存模型冷启动，用前十个接受帧确认新探针的符号、支路相加及下一帧保持关系。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
m='hrg_feedback_episode_native';assert(~bdIsLoaded(m),'请先关闭同名模型。');
load_system(fullfile(folder,[m '.slx']));guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
c=getVariable(get_param(m,'ModelWorkspace'),'c');
assert(c.p.dac_bits==16 && all(c.inputLevel==2) && numel(c.inputLevel)==6800);
q=Simulink.SimulationInput(m);q=q.setModelParameter('StopTime',num2str(10*c.frame*c.Ts,17));
o=wa82_sim(q);r=o.feedbackBranches67;d=o.driveTrace66;
assert(isequal(size(r),[10 17]) && size(d,1)==6400 && ~any(o.clipTicks));
assert(max(abs(r(:,2:5)+r(:,6:9)-r(:,10:13)),[],'all')<1e-12);
assert(max(abs([c.startCommand(:)';r(1:end-1,10:13)]-r(:,14:17)),[],'all')<1e-12);
assert(max(abs(diff(r(:,1))-c.frame*c.Ts))<1e-12);
% 十帧短跑中可单独对拍的前八帧实际电压，亦可在第66号的继承探针观察。
phase=(0:c.n-1)'*c.w*c.Ts;if isfield(c,'carrierPhase_rad'),phase=phase+c.carrierPhase_rad;end
for j=1:c.probeFrames
    ix=(j-1)*c.n+(1:c.n);
    raw=[cos(phase) sin(phase)]*reshape(r(j,14:17),2,2)';
    assert(max(abs(raw-d(ix,2:3)),[],'all')<1e-11);
    assert(isequal(min(c.dacMax,max(c.dacMin,round(raw/c.dacStep)*c.dacStep)),d(ix,4:5)));
end
fprintf('Saved native feedback probe: %d frame records and %d applied two-axis DAC ticks verified.\n',size(r,1),size(d,1));
end
