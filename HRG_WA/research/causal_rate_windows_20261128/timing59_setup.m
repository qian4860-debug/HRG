function [c,kernels]=timing59_setup(project,beta,offset,seed,polarity)
% 16 位 / 8 倍、五电极分时复用。只让真实角速率切换机电矩阵；时钟、校准和控制器全程共用。
arguments
    project (1,:) char
    beta (1,1) double
    offset (1,2) double {mustBeInteger}
    seed (1,3) double {mustBeInteger,mustBePositive}
    polarity (1,1) double {mustBeMember(polarity,[-1 1])}
end
calDir=fullfile(project,'research','adc_timing_calibration_20261126');
addpath(calDir,fullfile(project,'research','adc_robustness_20261123'), ...
    fullfile(project,'research','three_angle_observation_20261115'),'-end');
archive=jsondecode(fileread(fullfile(calDir,'timing56_holdout.json')));
chosen=arrayfun(@(p)p.bits==16 && isequal(p.offset_16(:)',offset),archive.calibrations);
assert(nnz(chosen)==1 && archive.calibrations(chosen).calibration.ok);
cal=archive.calibrations(chosen).calibration;
prior=jsondecode(fileread(fullfile(project,'research','three_angle_observation_20261115','split_bias_verification.json')));
splitCal=prior.modes(strcmp({prior.modes.mode},'tdm_shared')).calibration_rad_s;
speeds=[-.3 0 .3]; cfg=cell(1,3);
for i=1:3
    cfg{i}=timing56_config(project,16,beta,speeds(i),offset);
end
c=cfg{2}; c.duration=1.92; c.refOK=cal.ok; c.logDecimation=256;
c.timingIQ=timing56_rotation(c.w,cal.delay_s); c.delayEstimate_s=cal.delay_s;
c.firstSamplePickoff=c.pickoff;
c.p.noise_seed=seed(1); c.p.adc_dither_seeds=seed(2:3)';
c.biasWeights=splitCal(:,2); % 50 mHz 取冻结频差标定的第二列。
c.splitCalibration=splitCal;
c.plateauFrames=816; dt=c.frame*c.Ts; assert(abs(c.plateauFrames*dt-.48)<1e-12);
c.levelOrder=[2 2+polarity 2-polarity 2]; c.eventTime_s=(1:3)*c.plateauFrames*dt;
c.windowFrames=round([.080 .240]/dt); assert(isequal(c.windowFrames,[136 408]));
% 两档原生 FIR 共用一份角度历史，短窗在旧样本端补零。
for n=c.windowFrames
    x=(0:n-1)-(n-1)/2; key=sprintf('fit%d',round(1000*n*dt));
    c.(key)=[zeros(1,max(c.windowFrames)-n) 1000*x/(dt*(x*x'))];
end
for i=1:3
    q=cfg{i};
    assert(isequal(q.drive,c.drive) && isequal(q.detect,c.detect) && isequal(q.x0,c.x0));
    c.level(i)=struct('Ad',q.Ad,'Bd',q.Bd,'Af',q.Af,'As',q.As,'pickoff',q.pickoff);
    if nargout>1
        local=adc55_frame_kernel(q); local.adcDetect=c.detect*c.timingIQ;
        if i==1,kernels=local;else,kernels(i)=local;end %#ok<AGROW>
    end
end
assert(norm(c.level(1).As-c.level(3).As,'fro')>0,'角速率必须实际进入感测状态转移。');
end
