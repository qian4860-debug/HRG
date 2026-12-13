function receipt = split_reference_native_replay(cache, project, numpy_file)
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
% 原生 Simulink 测频包处理与积分回放。先用 prepare_rate_replay(cache,project)
% 生成闭环轨迹，并运行 score_rate_replay.py 生成 NumPy 对照回执，再调用本函数。
% 模型工作区内保存完整标称输入，直接打开 SLX 可重放；真值只在离线评分中使用。
folder = fileparts(mfilename('fullpath'));
if nargin < 2, project = fileparts(fileparts(folder)); end
if nargin < 3, numpy_file = fullfile(folder,'rate_replay.json'); end
model = 'hrg_split_reference_replay';
assert(~bdIsLoaded(model),'请先关闭同名模型再重建，避免覆盖打开的模型。');
scope = jsondecode(fileread(fullfile(cache,'catalog.json')));
selected = strcmp({scope.mode},'tdm_shared') & [scope.rate_mrad_s]==0.3 & [scope.split_mHz]==50;
traj = scope(selected); dt = traj.dt_s;
fid = fopen(fullfile(cache,traj.file),'rb','ieee-le'); assert(fid>=0);
cleanupFile = onCleanup(@() fclose(fid));
v = fread(fid,[2 Inf],'double').'; clear cleanupFile
t = (0:size(v,1)-1)'*dt;
fit = jsondecode(fileread(fullfile(project,'research','three_angle_observation_20261115','split_bias_verification.json')));
W = fit.modes(strcmp({fit.modes.mode},traj.mode)).calibration_rad_s;
e = jsondecode(fileread(fullfile(folder,'estimates.json')));
r = e.rows(strcmp({e.rows.run_id},'nominal_f050_r01'));
[replayData,ref] = inputs(t,dt,v,r,W);
build(model,folder,replayData,W,dt); cleanupModel = onCleanup(@() close_system(model,0));
nominal = run_case(model,replayData,ref,t);
% 构造只掉包的对照，保留观察量及包自身精度标志，使旧有效包自然到期。
usable = find([r.valid] & [r.split_est_mHz]<=50 & [r.t_s]<18,1);
assert(~isempty(usable));
dropped = r; dropped(usable+(1:2)) = [];
[stressData,stressRef] = inputs(t,dt,v,dropped,W);
stress = run_case(model,stressData,stressRef,t);
assert(nominal.startup_rejected && nominal.explicit_overrange_frames>0);
assert(stress.expired_valid_packet_frames > 0);
% 与 NumPy 按相同半开时间窗核对有效覆盖、空窗和角斜率误差。
np = jsondecode(fileread(numpy_file)); a = np.rows;
ix = strcmp({a.mode},traj.mode) & strcmp({a.run_id},r(1).run_id) & [a.rate_mrad_s]==0.3;
assert(nnz(ix)==1);
expected = a(ix).methods.estimated;
assert(abs(expected.frame_coverage-nominal.good_frames/numel(t)) <= 0.51e-6);
assert(isequaln(isnan(nominal.half_s_errors),isnan(expected.half_s_errors(:))));
mask = isfinite(nominal.half_s_errors);
assert(any(mask));
delta = max(abs(expected.half_s_errors(mask)-nominal.half_s_errors(mask)));
assert(delta < 1e-7);
receipt = struct('scope',"native held reference, quality gate and bias replay; diagnostic angle across gaps", ...
    'plant_file',traj.file,'witness_id',r(1).run_id,'dt_s',dt,'nominal',nominal,'drop_two_packets',stress, ...
    'max_half_window_error_vs_numpy_mrad_s',delta);
fid=fopen(fullfile(folder,'native_reference_replay.json'),'w','n','UTF-8'); assert(fid>=0);
closer = onCleanup(@() fclose(fid));
fprintf(fid,'%s\n',jsonencode(receipt,'PrettyPrint',true));
end

function [data,ref] = inputs(t,dt,v,r,W)
% 输入仅在真实到达时产生一个新包脉冲。在输出前一帧到当帧间到达的新包从当帧生效。
n=numel(t); packet=zeros(n,4);
freq=zeros(n,1); good=false(n,1); stale=good; over=good;
for i=1:numel(r)
    lo=find(t+1e-12 >= r(i).t_s,1);
    if isempty(lo), continue, end
    if i<numel(r), hi=find(t+1e-12 >= r(i+1).t_s,1); else, hi=[]; end
    if isempty(hi), hi=n+1; end
    vals=r(i).split_est_mHz; finite=isscalar(vals) && isfinite(vals);
    if ~finite, vals=0; end
    valid=r(i).valid && finite;
    packet(lo,:)=[1 vals valid r(i).valid_until_s];
    ix=lo:hi-1;
    fresh=t(ix)<r(i).valid_until_s-1e-12;
    good(ix)=valid & fresh & abs(vals)<=50;
    stale(ix)=valid & ~fresh & abs(vals)<=50;
    over(ix)=valid & fresh & abs(vals)>50;
    freq(ix)=vals*good(ix);
end
z=v(:,1); h=[ones(n,1) cos(z) sin(z) cos(2*z) sin(2*z)];
b0=h*W(:,1); d=h*(W(:,2)-W(:,1)); bias=b0+d.*(freq/50).^2;
integ=[0;cumsum(bias(1:end-1))*dt];
data=[t v packet]; ref=[good bias integ v(:,2)-integ stale over];
end

function score = run_case(model,data,ref,t)
in=Simulink.SimulationInput(model);
in=in.setVariable('replayData',data,'Workspace',model);
out=wa82_sim(in); y=out.referenceTrace;
assert(isequal(size(y),[numel(t),4]));
maxima=max(abs(y-ref(:,1:4)),[],1);
assert(maxima(1)==0 && all(maxima(2:4)<1e-11));
errors=nan(40,1);
dt=t(2);
for k=1:40
    ix=round((k-1)*0.5/dt)+1:round(k*0.5/dt);
    if all(y(ix,1))
        x=t(ix)-mean(t(ix)); ang=y(ix,4)-mean(y(ix,4));
        errors(k)=1000*(x'*ang)/(x'*x)-0.3;
    end
end
score=struct('frames',numel(t),'good_frames',nnz(y(:,1)), ...
    'maximum_gate_rate_integral_angle_differences',maxima, ...
    'startup_rejected',all(y(t<0.5,1)==0), ...
    'expired_valid_packet_frames',nnz(ref(:,5)),'explicit_overrange_frames',nnz(ref(:,6)), ...
    'half_s_errors',errors);
end

function build(m,folder,data,W,dt)
% 回放矩阵仅作工作区数据，各物理端口独立取列，真值留在离线判据。
file=wa82_parameters(m,folder,struct('frameDt',dt,'replayData',data,'weights',W));
load_system(file);
end
