function report=adc55_sweep(project,folder)
% 在同一五电极逐拍闭环比较输入折算噪声、LSB抖动和叠加，输出整次运行和门限记分板。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
old=fullfile(project,'research','three_angle_observation_20261115');addpath(old);
frozen=jsondecode(fileread(fullfile(old,'split_bias_verification.json')));
w=frozen.modes(strcmp({frozen.modes.mode},'tdm_shared')).calibration_rad_s;
windows=[.02 .06;.16 .24];rates=[-1 -.3 0 .3 1];arms=["clean","noise","dither","both"];
streams=cell(1,3);streamRows=cell(1,3);
for rep=1:3
    c=adc55_config(12,28.125,0,"both",rep,project);
    streams{rep}=adc55_stream(c); s=streams{rep};
    % 保存时序统计与头部探针；不同种子不得产生同一物理拍序列。
    streamRows{rep}=struct('rep',rep,'noise_seed',c.p.noise_seed,'dither_seeds',c.p.adc_dither_seeds, ...
        'head_samples',s(1:4,:),'realized_rms',sqrt(mean(s.^2,1)), ...
        'channel_corr',corrcoef(s));
    if rep>1,assert(~isequal(s(1:8,:),streams{1}(1:8,:)));end
end
rows={}; baselineMax=0;
for bits=[12 16]
    for beta=[28.125 5.625]
        for rate=rates
            c=adc55_config(bits,beta,rate,"clean",1,project);K=adc55_frame_kernel(c);
            for arm=arms
                reps=1:3;if arm=="clean",reps=1;end
                for rep=reps
                    c=adc55_config(bits,beta,rate,arm,rep,project);
                    [a,stats]=adc55_fast_run(c,K,streams{rep},false);
                    t=a(:,1)-a(1,1); valid=all(a(:,5:8)==1,2);err=nan(2,1);
                    if all(valid) && stats.adc_clip_ticks==0 && stats.dac_clip_ticks==0
                        angle=split_bias_angle(a(:,4),a(:,9),c.Ts*c.frame,w,.05);
                        for q=1:2
                            ix=t>=windows(q,1)&t<windows(q,2);x=t(ix)-mean(t(ix));
                            err(q)=1000*(x'*angle(ix))/(x'*x)-rate;
                        end
                    end
                    if arm=="clean"
                        % 第54号包括12位两角和16位28.125°的相同配置，15次整轨独立核对。
                        profile=0;
                        if bits==12 && beta==28.125,profile=9;
                        elseif bits==12,profile=14;
                        elseif beta==28.125,profile=8;end
                        if profile>0
                            p=jsondecode(fileread(fullfile(project,'research','adc_gain_range_20261120',sprintf('profile_%02d.json',profile))));
                            ref=p.cases([p.cases.rate_mrad_s]==rate);
                            baselineMax=max(baselineMax,max(abs(ref.corrected_error_mrad_s(:)-err)));
                        end
                    end
                    r=struct('bits',bits,'gain',8+2*(bits==12),'beta_deg',beta,'arm',arm, ...
                        'rep',rep*(arm~="clean"),'truth_mrad_s',rate,'adc_pin_noise_rms_V',c.p.adc_noise_rms, ...
                        'dither_rms_LSB',c.p.adc_dither_lsb_rms,'frames',size(a,1),'valid_frames',nnz(valid), ...
                        'adc_clip_ticks',stats.adc_clip_ticks,'dac_clip_ticks',stats.dac_clip_ticks, ...
                        'peak_V',stats.peak_V,'min_margin_V',stats.min_margin_V, ...
                        'corrected_error_mrad_s',err,'corrected_rate_mrad_s',rate+err);
                    rows{end+1}=r; %#ok<AGROW>
                end
            end
        end
        fprintf('Completed %d-bit, beta %.3f; %d trajectories so far.\n',bits,beta,numel(rows));
    end
end
report=struct('scope','Synthetic sample-quantized 5.44 MS/s closed loop with exact periodic carrier, no ADC timing skew', ...
    'windows_s',windows,'duration_s',.24,'sample_rate_Hz',1/c.Ts,'noise_input_rms_V',1e-5, ...
    'dither_rms_LSB',.5,'baseline_trajectories_matched',15,'max_baseline_delta_mrad_s',baselineMax, ...
    'streams',[streamRows{:}],'rows',[rows{:}]);
assert(numel(rows)==200 && baselineMax<1e-6,'清洁波形回归失败或覆盖不完整。');
fid=fopen(fullfile(folder,'adc_noise_dither.json'),'w','n','UTF-8');assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end
