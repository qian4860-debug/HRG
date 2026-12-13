function verify_timing65_saved(folder)
% 从保存的原生模型启动，核对新速率观察口及按实测相位计算的方向，覆盖最长窗的首次发布。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
m='hrg_zero_angle_attribution_native';assert(~bdIsLoaded(m),'请保存并关闭同名模型。');
load_system(fullfile(folder,[m '.slx']));guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
project=fileparts(fileparts(folder));addpath(fullfile(project,'research','matched_direction_windows_20261130'),'-end');
c=getVariable(get_param(m,'ModelWorkspace'),'c');table=jsondecode(fileread(fullfile(folder,'timing65_training.json')));
si=Simulink.SimulationInput(m);si=si.setModelParameter('StopTime','0.52');o=wa82_sim(si);
old=o.causalScore;status=o.direction62;lookup=o.lookup65;f=o.angleCandidates;diag=o.diagnostic65;
r=[old(:,[3 5]),status(:,3)];ok=logical([old(:,[4 6]),status(:,4)]);
[v,b,h,bias,support]=timing65_direction(r,ok,f(:,4),table,c.dirD,c.dirZ);
assert(isequaln(v,status(:,1)) && isequal(b,status(:,5:8)) && isequal(h,lookup(:,4:7)) && isequal(double(support),lookup(:,2)));
assert(max(abs(bias(support)-lookup(support,3)))<1e-10 && isequaln(diag(:,4),r(:,3)));
assert(find(ok(:,1),1)==136 && find(ok(:,2),1)==408 && find(ok(:,3),1)==816 && ~any(o.clipTicks));
fprintf('Saved native model: %d frames, all four candidate direction ports match.\n',size(r,1));
% 用第62号已冻结的静止轨迹核查兼容性，包含原表头矩阵、半拍偏移、扰动种子及累计角。
prior=fullfile(project,'research','matched_direction_windows_20261130');
keys=jsondecode(fileread(fullfile(prior,'timing62_key.json')));
labels=keys.rows;key=labels(find(arrayfun(@(x)x.seq==11 && x.beta_deg==34.21875 && isequal(x.offset_16(:)',[0 8]),labels),1));
blind=jsondecode(fileread(fullfile(prior,'timing62_blind.json')));row=blind.rows([blind.rows.id]==key.id);
s=jsondecode(fileread(fullfile(folder,'timing65_protocol.json')));s.frames=numel(blind.t);
[oldc,K]=timing65_setup(project,s,key.beta_deg,.05,0,key.seeds(:)');stream=adc55_stream(oldc);
[frame,st]=adc55_fast_run(oldc,K,stream,false);dt=oldc.frame*oldc.Ts;
a=split_bias_angle(frame(:,4),frame(:,9),dt,oldc.splitCalibration,.05);
assert(max(abs(a-row.angle_rad))<1e-13 && max(abs(frame(:,1)-blind.t))<1e-12 && ~st.adc_clip_ticks && ~st.dac_clip_ticks);
fprintf('Stage 62 compatibility: %d archived angles, max delta %.3g rad.\n',numel(a),max(abs(a-row.angle_rad)));
end
