function T=demo85d(mode,id)
% 第85D号原生整机快速复验（槽门控FastDAC + 闭环-24 deg一阶全通 + 全温全Q补偿 + 86B三源防护）。
% mode: 1=Continuous, 2=TDM_NonMux, 3=TDM_Mux（默认 3）。
% id  : 21..40（盲留出全温全Q/低速/冻结故障，默认 24：-40 C + Q=24000 极端老化恢复发布）。
if nargin<1,mode=3;end
if nargin<2,id=24;end
assert(isscalar(mode) && ismember(mode,1:3) && isscalar(id) && ismember(id,21:40));
root=fileparts(mfilename('fullpath'));old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
for f={'Parameter','tests','sense','Heading','final','readout','AFE_ADC','drive'},addpath(fullfile(root,f{1}));end
names={'Continuous','TDM_NonMux','TDM_Mux'};
m=['WA85D_Nav_' names{mode}];
assert(~bdIsLoaded(m),'请先关闭 %s',m);
load_system(fullfile(root,'final',[m '.slx']));c=onCleanup(@()close_system(m,0)); %#ok<NASGU>
[p,seed,freeze]=case85d(id);
if mode==1,p.prl=0.50;else,p.prl=0.25;end
in=input85(m,p,mode);in=in.setModelParameter('SimulationMode','accelerator');
in=in.setVariable('freeze86',freeze,'Workspace',m);
src={'ThermalX','ThermalY','NoiseX','NoiseY'};
for j=1:4,in=in.setBlockParameter([m '/Carrier/Condition/Source' src{j}],'Seed',num2str(seed+j));end
y=sim(in);v=y.yout;
keys=[strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86') ...
      strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold bias probeCode cmValid common domain witnessCV witnessW3')];
r=struct();for j=1:numel(keys),r.(keys{j})=double(v.getElement(j).Values.Data(:));end
r.t=(0:p.frames)'/1700;
T=table(r.t,r.angle_corr,r.angle_rad,r.angleValid,r.epoch,r.direction,r.domain,r.temp86,r.q86,...
    r.ap86,r.common,r.accepted,r.probeCode,r.cmHealthy,r.U86,r.boundOK,r.jointFault,r.cautionHold,...
    'VariableNames',{'seconds','diagnostic_rad','relative_rad','angleValid','epoch','direction','domain',...
    'estimated_C','effectiveQ','allpass24','common_mHz','packet','probeCode','cmHealthy','U_mHz','boundOK','jointFault','cautionHold'});
T(1,:)=[];q=T.seconds>1;b=polyfit(T.seconds(q),T.diagnostic_rad(q),1);
fprintf('WA85D_Nav_%s | case %d (T=%.1fC Q=%d w=%.0furad/s fz=%d): finalRate=%.4f urad/s, published=%d/1700, dir=%d/1700, boundOK=%d.\n',...
    names{mode},id,p.tempC,p.Q,p.omega*1e6,freeze,b(1)*1e6,nnz(T.angleValid(q)),nnz(T.direction(q)),nnz(T.boundOK));
disp(T(T.packet==1,{'seconds','estimated_C','effectiveQ','allpass24','common_mHz','probeCode','cmHealthy','U_mHz','boundOK','jointFault'}));
end
