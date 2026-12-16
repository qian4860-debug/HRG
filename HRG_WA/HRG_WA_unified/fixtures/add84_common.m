function [s,diag]=add84_common(s,opts)
% 第84号独立中心频率鉴频器的离线测量模型。相位累加、端点噪声和量化都独立于主参考。
% 同步边界由公共时钟提供，信号取自能观测中心频偏的理想辅助拾取通道，尚无硬件验证。
% 只读物理中心频偏(相对固定 6800 Hz 的 mHz)、时间戳和到达脉冲；不读类别或参考数值。
% 输出 common_mHz 是区间均值。commonValid 和 commonT1 在报文到达时检查，间隙保持。
% 过期 staleFrames 以完整 425 帧为单位，missing=true 为全缺失。diag 只供离线计分。
if nargin<2,opts=struct;end
cfg=struct('seed',840731,'sigma_rad',11e-6,'lsb_rad',2e-6,'staleFrames',0,...
    'missing',false,'origin',212,'initial_mHz',200,'bias_mHz',0);
for a=fieldnames(opts)'
    assert(isfield(cfg,a{1}),'未知共模传感器参数 %s',a{1});
    cfg.(a{1})=opts.(a{1});
end
fs=1700; N=425; n=numel(s.refStrobe);
assert(n==numel(s.refT1) && n>=N+1);
validateattributes(cfg.origin,{'numeric'},{'scalar','integer','nonnegative','<',n-N});
validateattributes(cfg.staleFrames,{'numeric'},{'scalar','integer','nonnegative'});
validateattributes(cfg.sigma_rad,{'numeric'},{'scalar','real','finite','nonnegative'});
validateattributes(cfg.lsb_rad,{'numeric'},{'scalar','real','finite','positive'});
assert(isscalar(cfg.missing));
truth=cfg.initial_mHz+zeros(n,1);
if isfield(s,'df0True_mHz'),truth=s.df0True_mHz(:);end
assert(numel(truth)==n && all(isfinite(truth)));
% 物理频偏只作为传感器输入，输出通过量化相位的圆周差分求得。
phase=[0;cumsum(truth+cfg.bias_mHz)]*(2*pi/(fs*1000));
endpoint=(cfg.origin:N:n-1)';
seed=RandStream('mt19937ar','Seed',cfg.seed);
v=phase(endpoint+1)+cfg.sigma_rad*randn(seed,numel(endpoint),1);
v=atan2(sin(v),cos(v)); v=round(v/cfg.lsb_rad)*cfg.lsb_rad;
d=diff(v); freq=atan2(sin(d),cos(d))*(fs*1000/(2*pi*N));
% 采样端点不随主参考数据变化。独立时标早于当前参考时仍输出旧值及其真实时标。
s.common_mHz=zeros(n,1);s.commonT1=-ones(n,1);s.commonValid=zeros(n,1);
arrival=find(s.refStrobe(:)==1); last=[arrival(2:end)-1;n];
for q=1:numel(arrival)
    k=arrival(q); stamp=min(s.refT1(k),k-1)-cfg.staleFrames;
    j=find(endpoint(2:end)<=stamp,1,'last');
    if isempty(j)||cfg.missing,continue;end
    slots=k:last(q);
    s.common_mHz(slots)=freq(j);s.commonT1(slots)=endpoint(j+1);s.commonValid(slots)=1;
end
if nargout>1
    mean0=diff(phase(endpoint+1))*(fs*1000/(2*pi*N))-cfg.bias_mHz;
    diag=struct('config',cfg,'t1',endpoint(2:end),'error_mHz',freq-mean0,...
        'rms_mHz',sqrt(mean((freq-mean0).^2)),'max_mHz',max(abs(freq-mean0)));
end
end
