function report=timing56_sweep(project,folder,referenceDir,fastDir)
% 独立参考训练后冻结两通道延迟。比较同一闭环、同一波形上有无数字 I/Q 相位补偿。
% 所有盲测速率均由斜率得到；速率真值仅供构造物理激励、安排不同种子和最终评分。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    referenceDir (1,:) char=fileparts(mfilename('fullpath'))
    fastDir (1,:) char=fullfile(project,'research','adc_robustness_20261123')
end
addpath(fastDir,referenceDir,fullfile(project,'research','three_angle_observation_20261115'));
addpath(fileparts(mfilename('fullpath'))); % 工作副本对拍或正式部署均选用本轮接口。
base=jsondecode(fileread(fullfile(project,'research','three_angle_observation_20261115','split_bias_verification.json')));
w=base.modes(strcmp({base.modes.mode},'tdm_shared')).calibration_rad_s;
windows=[.02 .06;.16 .24]; offsets=[0 0;0 1;0 -1;1 0;-1 0;1 1;-1 -1;0 8];
rates=[-.3,0,.3];angles=[28.125,61.875];refSeed=560071; fs=5440000;
streams=cell(1,3);
for i=1:3
    c=timing56_config(project,12,angles(1),rates(i),[0 0]);
    streams{i}=adc55_stream(c);
end
rows={}; calibrations={};
for bits=[12 16]
    for k=1:size(offsets,1)
        off=offsets(k,:);one=timing56_estimate(timing56_reference_capture(bits,off/(16*fs),refSeed));
        calibrations{end+1}=struct('bits',bits,'offset_16',off,'ref_seed',refSeed,'calibration',one); %#ok<AGROW>
        for beta=angles
            for i=1:3
                speed=rates(i);[c,nominal]=timing56_config(project,bits,beta,speed,off);
                K=adc55_frame_kernel(c);
                % 最初一个尚未进入有效窗的接通拍仅用于余量诊断。对提前通道在接通瞬间
                % 记录一次，避免将前一浮空段误按感测矩阵反推；所有有效窗内采样均保持指定偏移。
                axesEarly=find(off<0);K.cv(axesEarly,:)=nominal(axesEarly,:);
                for corrected=[false true]
                    r=struct('bits',bits,'beta_deg',beta,'offset_16',off,'truth_mrad_s',speed,...
                        'calibrated',corrected,'ref_ok',one.ok,'ref_delay_s',one.delay_s,...
                        'noise_seed',c.p.noise_seed,'dither_seeds',c.p.adc_dither_seeds(:)',...
                        'frames',0,'valid_frames',0,'adc_clip_ticks',0,'dac_clip_ticks',0,...
                        'min_margin_V',NaN,'rate_mrad_s',[NaN NaN],'error_mrad_s',[NaN NaN]);
                    if ~corrected || one.ok
                        if corrected,K.adcDetect=c.detect*timing56_rotation(c.w,one.delay_s);end
                        [a,stats]=adc55_fast_run(c,K,streams{i},false);
                        r.frames=size(a,1);valid=all(a(:,5:8)==1,2);r.valid_frames=nnz(valid);
                        r.adc_clip_ticks=stats.adc_clip_ticks;r.dac_clip_ticks=stats.dac_clip_ticks;
                        r.min_margin_V=stats.min_margin_V;
                        if all(valid) && ~r.adc_clip_ticks && ~r.dac_clip_ticks
                            t=a(:,1)-a(1,1);angle=split_bias_angle(a(:,4),a(:,9),c.frame*c.Ts,w,.05);
                            for j=1:2
                                use=t>=windows(j,1) & t<windows(j,2);x=t(use)-mean(t(use));
                                r.rate_mrad_s(j)=1e3*(x'*angle(use))/(x'*x);
                            end
                            r.error_mrad_s=r.rate_mrad_s-speed;
                        end
                    end
                    rows{end+1}=r; %#ok<AGROW>
                end
            end
        end
        fprintf('timing56 %d bit: X/Y = %d/%d of 1/16 tick, %d trajectories\n',bits,off,numel(rows));
    end
end
assert(numel(rows)==192 && numel(calibrations)==16);
report=struct('scope','absolute aperture vs a known phase at each ADC input; synthetic closed loop',...
    'sample_rate_Hz',fs,'duration_s',.24,'windows_s',windows,'noise_input_rms_V',1e-5,...
    'dither_rms_LSB',.5,'ref_seed',refSeed,'calibrations',[calibrations{:}],'rows',[rows{:}]);
fid=fopen(fullfile(folder,'timing56_sweep.json'),'w','n','UTF-8');assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end
