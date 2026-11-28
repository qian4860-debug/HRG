function report=timing58_sweep(project,folder)
% 五电极分时复用。重放第56号校准后的三条留出速率，分别开启输入电压噪声和非减法抖动。
% 每个独立种子组都在同一0.48 s角度轨迹上评分四个预设窗口；参考估计及频差校准来自已冻结文件。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
lastDir=fullfile(project,'research','adc_timing_calibration_20261126');
angleDir=fullfile(project,'research','three_angle_observation_20261115');
addpath(lastDir,angleDir,fullfile(project,'research','adc_robustness_20261123'));
prior=jsondecode(fileread(fullfile(lastDir,'timing56_holdout.json')));
split=jsondecode(fileread(fullfile(angleDir,'split_bias_verification.json')));
weights=split.modes(strcmp({split.modes.mode},'tdm_shared')).calibration_rad_s;
bits=16; beta=39.375; rates=[-.3 0 .3]; windows=[.02 .06;.16 .24;.16 .40;.32 .40];
offsets=[0 0;0 8]; arms=["clean","noise","dither","both"]; seconds=.48; fs=5440000;
% 每行一条完整噪声流（噪声X、抖动X、抖动Y）。噪声Y始终使用噪声X种子加1。
% 组1按负、零、正排列重放旧置换3。组2/3在读取本轮速率前冻结，全部使用新种子。
banks={ [230003 251147 781163;140009 631113 941177;180043 331117 581227], ...
        [450211 982273 816139;450239 982301 816167;450269 982327 816191], ...
        [751231 281717 379549;751259 281743 379573;751291 281777 379607] };
rows={}; time=[]; maxRegression=0; regressions=0;
for group=1:numel(banks)
    for i=1:numel(rates)
        speed=rates(i); seeds=banks{group}(i,:);
        c=timing56_config(project,bits,beta,speed,[0 0]); c.duration=seconds;
        c.p.noise_seed=seeds(1); c.p.adc_dither_seeds=seeds(2:3)';
        stream=adc55_stream(c);
        for k=1:size(offsets,1)
            off=offsets(k,:); c=timing56_config(project,bits,beta,speed,off); c.duration=seconds;
            c.p.noise_seed=seeds(1); c.p.adc_dither_seeds=seeds(2:3)';
            % 同步与半拍分别读取其原始参考估计，角度/速率/本轮种子均不进入相位估计器。
            choose=arrayfun(@(r) r.bits==bits && isequal(r.offset_16(:)',off),prior.calibrations);
            frozen=prior.calibrations(choose); assert(isscalar(frozen) && frozen.calibration.ok);
            K=adc55_frame_kernel(c);
            K.adcDetect=c.detect*timing56_rotation(c.w,frozen.calibration.delay_s);
            for arm=arms
                c.p.adc_noise_rms=80e-6*ismember(arm,["noise","both"]);
                c.p.adc_dither_lsb_rms=.5*ismember(arm,["dither","both"]);
                [a,stats]=adc55_fast_run(c,K,stream,false);
                valid=all(a(:,5:8)==1,2); t=a(:,1)-a(1,1);
                if isempty(time),time=t;else,assert(isequal(time,t));end
                angle=nan(size(t)); output=nan(1,size(windows,1));
                mask=t>=windows(:,1)' & t<windows(:,2)';
                if all(valid) && stats.adc_clip_ticks==0 && stats.dac_clip_ticks==0
                    angle=split_bias_angle(a(:,4),a(:,9),c.frame*c.Ts,weights,.05);
                    for w=1:size(windows,1)
                        ix=mask(:,w); x=t(ix)-mean(t(ix));
                        output(w)=1e3*(x'*angle(ix))/(x'*x);
                    end
                end
                if group==1 && arm=="both"
                    % 两个旧窗口须同时复现。新增拟合窗和新种子不参与此回归。
                    choose=arrayfun(@(r)r.bits==bits && r.beta_deg==beta && r.truth_mrad_s==speed ...
                        && r.permutation==3 && r.calibrated && isequal(r.offset_16(:)',off),prior.rows);
                    ref=prior.rows(choose);assert(isscalar(ref) && ref.noise_seed==seeds(1) ...
                        && isequal(ref.dither_seeds(:)',seeds(2:3)));
                    delta=max(abs(ref.rate_mrad_s(:)'-output(1:2)));
                    assert(delta<1e-7,'第56号两窗基线未复现。');
                    maxRegression=max(maxRegression,delta);regressions=regressions+1;
                end
                rows{end+1}=struct('bits',bits,'beta_deg',beta,'offset_16',off,'seed_group',group, ...
                    'truth_mrad_s',speed,'arm',arm,'noise_seed',seeds(1),'dither_seeds',seeds(2:3), ...
                    'ref_ok',frozen.calibration.ok,'ref_delay_s',frozen.calibration.delay_s, ...
                    'adc_pin_noise_rms_V',c.p.adc_noise_rms,'dither_rms_LSB',c.p.adc_dither_lsb_rms, ...
                    'frames',size(a,1),'valid_frames',nnz(valid),'adc_clip_ticks',stats.adc_clip_ticks, ...
                    'dac_clip_ticks',stats.dac_clip_ticks,'min_margin_V',stats.min_margin_V, ...
                    'angle_rad',angle,'rate_mrad_s',output,'error_mrad_s',output-speed, ...
                    'window_frames',sum(mask,1)); %#ok<AGROW>
            end
        end
        fprintf('第58号组%d，输入%+.1f mrad/s，累计%d条。\n',group,speed,numel(rows));
    end
end
assert(numel(rows)==72 && regressions==6);
report=struct('scope','frozen reference, 16-bit G8, sampled-input noise x voltage dither; fixed quantization and DAC', ...
    'sample_rate_Hz',fs,'duration_s',seconds,'beta_deg',beta,'windows_s',windows,'frame_time_s',time, ...
    'noise_input_rms_V',10e-6,'dither_rms_LSB',.5,'baseline_trajectories',regressions, ...
    'max_baseline_rate_delta_mrad_s',maxRegression,'rows',[rows{:}]);
fid=fopen(fullfile(folder,'timing58_sweep.json'),'w','n','UTF-8'); assert(fid>=0);
closeFile=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));
end
