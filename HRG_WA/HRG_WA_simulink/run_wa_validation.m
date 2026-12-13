function report = run_wa_validation()
% 沿用原 23 个判据。使用分离实标量的 MATLAB RK4、原生包络和独立载波参考。
% 只在离线评分器里做复数及矩阵运算，不向模型传递拼接时序。
root=fileparts(mfilename('fullpath'));addpath(fullfile(root,'Parameter'));
if ~isfile(fullfile(root,'hrg_wa_envelope.slx')),build_wa_models();end
load_system(fullfile(root,'hrg_wa_envelope.slx'));
load_system(fullfile(root,'hrg_wa_carrier.slx'));
report=struct('matlab',version,'model','WA scalar v82','tests',[]);
tests=struct('name',{},'metric',{},'limit',{},'pass',{});
% Exact energy decay and stationary azimuth, with no feedback.
p=ideal();p.loopEnable=0;p.omega=0;p.duration=10;p.gamma=.05;
o=runenv(p);t=o.obsEnergy.Time;E=o.obsEnergy.Data;
check('free_decay_relative_error',max(abs(E./(p.initialEnergy*exp(-2*p.gamma*t))-1)),1e-8);
check('zero_input_angle_rad',max(abs(o.yout.getElement(1).Values.Data(:))),1e-8);
% Several four-angle wraps in both directions. No plant truth is used by nav.
for rate=[-300 300]
    p=ideal();p.loopEnable=0;p.omega=rate*pi/180;p.duration=5;
    o=runenv(p);theta=o.yout.getElement(1).Values;tn=theta.Time;
    check(sprintf('ideal_%+d_angle_rad',rate),max(abs(theta.Data-p.omega*tn)),1e-7);
    check(sprintf('ideal_%+d_rate_rad_s',rate),abs(o.yout.getElement(2).Values.Data(end)-p.omega),1e-7);
end
% Damping and stiffness axes are physically rotated by FOUR rim angles.
p=ideal();p.loopEnable=0;p.omega=.4;p.splitHz=.04;p.dgamma=.003;p.duration=4;
o=runenv(p);z0=wa_initial(p);
Ad=axisTensor(p.dampingAxis);Ak=axisTensor(p.stiffnessAxis);
A=-p.gamma*eye(2)-.5*p.dgamma*Ad-1i*pi*p.splitHz*Ak-2*p.bryan*p.omega*[0 -1;1 0];
expected=expm(A*p.duration)*z0;
actual=[o.zXI.Data(end)+1i*o.zXQ.Data(end);o.zYI.Data(end)+1i*o.zYQ.Data(end)];
check('split_damping_expm_state_error',max(abs(actual-expected)),1e-8);
% Three loop closure including PLL detuning, plus recovery from ellipse.
p=ideal();p.initialQuadRatio=.15;p.detuningHz=.2;p.duration=20;
o=runenv(p);
check('closed_energy_error',abs(o.obsEnergy.Data(end)-1),.005);
check('closed_quadrature_ratio',abs(o.obsQuadrature.Data(end)/o.obsEnergy.Data(end)),.002);
check('pll_frequency_error_hz',abs(o.cmd_pll.Data(end)-p.detuningHz),.005);
check('closed_rate_error_deg_s',abs(o.yout.getElement(2).Values.Data(end)-p.omega)*180/pi,.02);
closed=o;
% Virtual precession is an actuator injection, removed only at navigation.
p=ideal();p.omega=0;p.virtualRate=120*pi/180;p.duration=6;
o=runenv(p);
check('virtual_cancel_angle_rad',abs(o.yout.getElement(1).Values.Data(end)),1e-7);
check('virtual_cancel_rate_rad_s',abs(o.yout.getElement(2).Values.Data(end)),1e-7);
% Temperature shifts resonance, tested through measured PLL correction.
p=ideal();p.temperature=26;p.duration=20;
o=runenv(p);target=p.f0*p.temperatureCoeff;
check('temperature_pll_error_hz',abs(o.cmd_pll.Data(end)-target),.005);
% Gain mismatch must visibly change angle: a deliberately nonideal case.
p=ideal();p.loopEnable=0;p.detect=diag([1.05 .95]);p.duration=3;
o=runenv(p);err=max(abs(o.yout.getElement(1).Values.Data(:)-p.omega*o.yout.getElement(1).Values.Time));
check('gain_error_observable_inverse_rad',1/max(err,eps),1/(.1*pi/180));
% Invalid measurements freeze navigation and re-anchor without a jump.
p=ideal();
[last,theta,speed,anchor]=wa_nav_step(1,1,0,0,0,0,0,0,p);
[last,theta,speed,anchor,ok]=wa_nav_step(0,0,0,last,theta,speed,anchor,0,p);
assert(~ok && ~anchor && last==0 && theta==0 && speed==0);
[~,position]=wa_nav_step(1,cos(1.2),sin(1.2),last,theta,speed,anchor,0,p);
check('dropout_reanchor_jump_rad',abs(position-theta),eps);
% Carrier reference with constant rate: analytic 4-state matrix exponential.
p=ideal();p.loopEnable=0;p.duration=.02;p.fullStep=1/(100*p.f0);p.splitHz=.04;
o=sim(wa_carrier_input(p));
w=2*pi*p.f0;J=[0 -1;1 0];
D=2*p.gamma*eye(2);K=w*w*eye(2)-w*2*pi*p.splitHz*axisTensor(p.stiffnessAxis);
Af=[zeros(2) eye(2);-K -D-4*p.bryan*p.omega*J];
z0=wa_initial(p);x0=[real(z0);-w*imag(z0)];
xexact=expm(Af*p.duration)*x0;
x=zeros(4,1);for k=1:4, x(k)=o.yout.getElement(k).Values.Data(end);end
% Compare displacement and velocity/w0 in the same displacement units.
scale=[1;1;1/w;1/w];
check('carrier_matrix_expm_normalized_error',norm(scale.*(x-xexact))/norm(scale.*xexact),2e-4);
% Reconstruct rotating envelope from independently simulated carrier states.
tc=o.yout.getElement(1).Values.Time;xc=zeros(numel(tc),4);for k=1:4,xc(:,k)=o.yout.getElement(k).Values.Data;end
zc=(xc(:,1:2)-1i*xc(:,3:4)/w).*exp(-1i*w*tc);
A=-p.gamma*eye(2)-1i*pi*p.splitHz*axisTensor(p.stiffnessAxis)-2*p.bryan*p.omega*J;
ze=expm(A*p.duration)*z0;
check('carrier_vs_envelope_error',norm(zc(end,:).'-ze)/norm(ze),.002);
% A wrong Coriolis sign really changes the simulated navigation output.
p=ideal();p.loopEnable=0;p.duration=2;
o=runenv(p);wrong=p;wrong.bryan=.30;last=0;theta=0;speed=0;anchor=0;
for k=1:numel(o.obsEnergy.Time)
    [last,theta,speed,anchor]=wa_nav_step(o.obsEnergy.Data(k),o.obsDifference.Data(k),...
        o.obsCross.Data(k),last,theta,speed,anchor,0,wrong);
end
negativeError=abs(theta-p.omega*p.duration);
check('wrong_bryan_negative_control_missed',double(negativeError<.01),0);
% Smooth direction reversal: oracle integrates the actual table analytically.
p=ideal();p.loopEnable=0;p.duration=4; p.omega=0; p.sineAmp=100*pi/180; p.sineW=pi;
t=(0:p.Ts:p.duration).'; o=runenv(p);
oracle=p.sineAmp*(1-cos(p.sineW*t))/p.sineW;
check('rate_reversal_angle_error_rad',max(abs(o.yout.getElement(1).Values.Data(:)-oracle)),1e-6);
% The actual shared head profile includes split/damping/channel errors.
p=wa_parameters();p.duration=16;o=runenv(p);
tail=o.obsEnergy.Time>12;
check('nominal_profile_energy_error',max(abs(o.obsEnergy.Data(tail)-p.energyTarget)),.02);
check('nominal_profile_quadrature_ratio',max(abs(o.obsQuadrature.Data(tail)./o.obsEnergy.Data(tail))),.03);
check('nominal_profile_rate_error_deg_s',max(abs(o.yout.getElement(2).Values.Data(tail)-p.omega))*180/pi,1);
% 同时激发轴不正交、虚拟进动、温漂、控制限幅和量化，让两个实现独立计算。
for bits=[0 15]
    p=wa_parameters();p.duration=0.45;p.iqBits=bits;p.detectCubic=.012;
    p.temperature=25.25;p.virtualRate=.7;p.drive=[1 .025;-.02 .99];p.energyLimit=.03;
    p.sineAmp=1.5;p.sineW=5;p.detuningHz=.12;
    o=runenv(p);[~,angle,speed,E,Q,f,ok]=wa_simulate(p);
    check(sprintf('scalar_RK4_angle_%d',bits),max(abs(angle-o.yout.getElement(1).Values.Data)),1e-8);
    check(sprintf('scalar_RK4_rate_%d',bits),max(abs(speed-o.yout.getElement(2).Values.Data)),1e-7);
    check(sprintf('scalar_RK4_energy_%d',bits),max(abs(E-o.obsEnergy.Data)),1e-8);
    check(sprintf('scalar_RK4_quad_%d',bits),max(abs(Q-o.obsQuadrature.Data)),1e-8);
    check(sprintf('scalar_RK4_pll_%d',bits),max(abs(f-o.cmd_pll.Data)),1e-8);
    check(sprintf('scalar_RK4_valid_%d',bits),nnz(ok~=o.yout.getElement(3).Values.Data),0);
end
% 非等间距温变、虚拟速率和反向转动，检查三路逐时输入未串线。
p=wa_parameters();p.duration=.4;p.profileTime=[0 .033 .126 .315 .4];
p.rateTrace=[-.2 .6 -.1 .8 -.3];p.tempTrace=[25 25.3 24.8 25 25.1];
p.virtualTrace=[0 .3 .1 -.2 .05];
o=runenv(p);[~,angle,rate,energy,~,pll]=wa_simulate(p);
check('profile_angle_rad',max(abs(o.yout.getElement(1).Values.Data-angle)),1e-8);
check('profile_speed_rad_s',max(abs(o.yout.getElement(2).Values.Data-rate)),1e-7);
check('profile_energy',max(abs(o.obsEnergy.Data-energy)),1e-8);
check('profile_pll_Hz',max(abs(o.cmd_pll.Data-pll)),1e-8);
report.tests=tests;report.pass=all([tests.pass]);
report.referenceNote='Analytic/expm checks are independent of plant RHS; all tolerances fixed in source.';
outdir=fullfile(root,'evidence','wa82');if ~isfolder(outdir),mkdir(outdir);end
fid=fopen(fullfile(outdir,'validation_results.json'),'w');fwrite(fid,jsonencode(report,PrettyPrint=true),'char');fclose(fid);
% Text vectors are intentionally versioned, unlike disposable .mat outputs.
tableout=table(closed.obsEnergy.Time,closed.obsEnergy.Data,closed.obsQuadrature.Data,closed.cmd_pll.Data, ...
 'VariableNames',{'time_s','energy','quadrature','pll_hz'});
writetable(tableout(1:20:end,:),fullfile(outdir,'closed_loop_trace.csv'));
fig=figure('Visible','off','Position',[50 50 1000 650]);
subplot(2,2,1);plot(closed.obsEnergy.Time,closed.obsEnergy.Data);grid on;ylabel('Normalized energy');xlabel('Time (s)');
subplot(2,2,2);plot(closed.obsEnergy.Time,closed.obsQuadrature.Data);grid on;ylabel('Quadrature invariant');xlabel('Time (s)');
subplot(2,2,3);plot(closed.obsEnergy.Time,closed.cmd_pll.Data);grid on;ylabel('PLL correction (Hz)');xlabel('Time (s)');
subplot(2,2,4);plot(closed.obsEnergy.Time,closed.yout.getElement(2).Values.Data*180/pi);grid on;ylabel('Estimated rate (deg/s)');xlabel('Time (s)');
exportgraphics(fig,fullfile(root,'validation_plot.png'));close(fig);
assert(report.pass,'Behavioral scoreboard failed');
fprintf('PASS: %d behavioral scoreboard checks.\n',numel(tests));

    function check(name,metric,limit)
        passed=isfinite(metric)&&metric<=limit;
        tests(end+1)=struct('name',name,'metric',metric,'limit',limit,'pass',passed);
        fprintf('%s: %.12g <= %.12g : %d\n',name,metric,limit,passed);
    end
end
function p=ideal()
p=wa_parameters();
p.dgamma=0;p.splitHz=0;p.duffingHz=0;p.detect=eye(2);p.detectPhase=[0;0];p.drive=eye(2);
end
function o=runenv(p)
o=sim(wa_sim_input(p));
end
function A=axisTensor(theta)
A=[cos(4*theta) sin(4*theta);sin(4*theta) -cos(4*theta)];
end
