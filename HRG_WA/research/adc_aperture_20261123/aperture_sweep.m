function report=aperture_sweep(root,folder,fastDir)
% 周期载波与名义解调时钟保持不动，比较量化前两路采样错位。结果只描述静态确定性侧偏。
arguments
    root (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    fastDir (1,:) char=fullfile(root,'research','adc_robustness_20261123')
end
addpath(fastDir,fullfile(root,'research','three_angle_observation_20261115'));
ref=jsondecode(fileread(fullfile(root,'research','three_angle_observation_20261115','split_bias_verification.json')));
W=ref.modes(strcmp({ref.modes.mode},'tdm_shared')).calibration_rad_s;
offsets=[0 0;0 1;1 0;0 4;4 0;4 4]; windows=[.02 .06;.16 .24];
rows={}; checkTraces={};
for bits=[12 16]
    for beta=[28.125 61.875]
        for speed=[-1 -.3 0 .3 1]
            for o=1:size(offsets,1)
                offset=offsets(o,:);
                [c,delta]=aperture_config(root,bits,beta,speed,offset);
                check=(bits==12 && beta==28.125 && speed==-.3 && isequal(offset,[0 4])) || ...
                    (bits==16 && beta==61.875 && speed==.3 && isequal(offset,[4 0]));
                [obs,stats,codes]=adc55_fast_run(c,adc55_frame_kernel(c),[],check);
                t=obs(:,1)-obs(1,1);
                valid=all(obs(:,5:8)==1,2);
                errorRate=nan(1,2);
                if all(valid) && stats.adc_clip_ticks==0 && stats.dac_clip_ticks==0
                    comp=split_bias_angle(obs(:,4),obs(:,9),c.frame*c.Ts,W,.05);
                    for j=1:2
                        sel=t>=windows(j,1) & t<windows(j,2); x=t(sel)-mean(t(sel));
                        errorRate(j)=1000*(x'*comp(sel))/(x'*x)-speed;
                    end
                end
                rows{end+1}=struct('bits',bits,'gain',8+2*(bits==12),'beta_deg',beta,'speed_mrad_s',speed,...
                    'offset_eighths',offset,'offset_ns',offset*c.Ts*1e9/8,'sample_composition_delta',delta,...
                    'frames',numel(t),'valid_frames',sum(valid),'adc_clipped_samples',stats.adc_clip_ticks,...
                    'dac_clipped_samples',stats.dac_clip_ticks,'min_connected_headroom_V',stats.min_margin_V,...
                    'errors_mrad_s',errorRate,'passed',abs(errorRate)<=.25); %#ok<AGROW>
                if check
                    checkTraces{end+1}=struct('bits',bits,'beta_deg',beta,'speed_mrad_s',speed,'offset_eighths',offset,...
                        'frame_times_s',t,'azimuth4_rad',obs(:,4),'body_rad',obs(:,9),'corrected_error_mrad_s',errorRate,...
                        'valid_samples',size(codes.adc,1),'valid_codes_sum',sum(codes.adc),'valid_codes_sum_sq',sum(codes.adc.^2));
                end
            end
        end
        fprintf('%g bit, beta %g deg done\n',bits,beta);
    end
end
report=struct('mode','tdm_shared','frequency_Hz',6800,'fs_Hz',1/c.Ts,'split_mHz',50,...
    'ADC_range_Vpp',2,'DAC_bits',14,'noise_and_dither',false,'windows_s',windows,...
    'scope','fixed independent physical ADC apertures; original uniform digital reference, no random jitter', ...
    'cases',[rows{:}],'check_traces',[checkTraces{:}]);
fid=fopen(fullfile(folder,'aperture_results.json'),'w','n','UTF-8'); assert(fid>=0);
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));
end
