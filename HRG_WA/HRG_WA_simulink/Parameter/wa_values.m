function v=wa_values(p)
% 将表头配置分解为具名标量参数。仅在初始化时计算轴张量与初始条件。
wa_validate_parameters(p);
assert(p.iqFullScale>0 && p.rateTau>0 && p.energyThreshold>0 && p.angleThreshold>0);
v=struct;
v.wa_sineAmp=0; v.wa_sineW=pi;
for key=fieldnames(p)'
    a=p.(key{1});
    if (isnumeric(a)||islogical(a)) && isscalar(a), v.(['wa_' key{1}])=double(a); end
end
% 可选独立曲线为绝对值，时间单位 s。无曲线时仍取原有常数。
if isfield(p,'profileTime'),ts=p.profileTime;else,ts=[0 p.duration];end
validateattributes(ts,{'double'},{'vector','finite','real','increasing'});
assert(numel(ts)>=2 && ts(1)<=0 && ts(end)>=p.duration,'时间轴必须覆盖整段仿真');
v.wa_profileTime=ts(:)';
v.wa_omega_table=channel(p,'rateTrace',ts,p.omega);
v.wa_temperature_table=channel(p,'tempTrace',ts,p.temperature);
v.wa_virtualRate_table=channel(p,'virtualTrace',ts,p.virtualRate);
assert(4*p.bryan*(max(abs(v.wa_omega_table))+abs(v.wa_sineAmp)+max(abs(v.wa_virtualRate_table)))*p.Ts<.8*pi,...
    '独立速率曲线超过解缠采样范围');
for i=1:2
    for j=1:2
        v.(sprintf('m%d%d',i,j))=p.detect(i,j);
        v.(sprintf('d%d%d',i,j))=p.drive(i,j);
    end
end
v.phaseX=p.detectPhase(1); v.phaseY=p.detectPhase(2);
v.quantScale=(2^(max(p.iqBits,2)-1)-1)/p.iqFullScale;
v.gxx=-p.gamma-.5*p.dgamma*cos(4*p.dampingAxis);
v.gxy=-.5*p.dgamma*sin(4*p.dampingAxis);
v.gyy=-p.gamma+.5*p.dgamma*cos(4*p.dampingAxis);
v.kxx=-pi*p.splitHz*cos(4*p.stiffnessAxis);
v.kxy=-pi*p.splitHz*sin(4*p.stiffnessAxis);
a=sqrt(p.initialEnergy/(1+p.initialQuadRatio^2)); b=a*p.initialQuadRatio;
v.xI0=a*cos(2*p.initialTheta); v.yI0=a*sin(2*p.initialTheta);
v.xQ0=-b*sin(2*p.initialTheta); v.yQ0=b*cos(2*p.initialTheta);
v.wa_invRate=1-exp(-p.Ts/p.rateTau);
end

function value=channel(p,key,ts,base)
if isfield(p,key)
    x=p.(key);validateattributes(x,{'double'},{'vector','real','finite','numel',numel(ts)});
    value=x(:)';
else
    value=repmat(base,1,numel(ts));
end
end
