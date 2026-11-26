function report=aperture_joint_holdout(project,folder,fastDir,apertureDir)
% 在独立留出种子上联合施加 ADC 端电压噪声、非减法抖动和一路固定采样偏移。
% 对照与偏移组及正负速率共享各自重复的扰动流，按整轨发布、削顶、方向和增益评分。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    fastDir (1,:) char=fullfile(project,'research','adc_robustness_20261123')
    apertureDir (1,:) char=fileparts(mfilename('fullpath'))
end
addpath(fastDir,apertureDir,fullfile(project,'research','three_angle_observation_20261115'));
baseline=jsondecode(fileread(fullfile(project,'research','three_angle_observation_20261115','split_bias_verification.json')));
cal=baseline.modes(strcmp({baseline.modes.mode},'tdm_shared')).calibration_rad_s;
% 试前选定整轨种子，每行依次为噪声 X（Y 用 X+1）、抖动 X、抖动 Y。
seeds=[32749 1804289383 846930887;65539 1681692777 1714636915];
beta=28.125; rates=[-.3 0 .3]; windows=[.02 .06;.16 .24]; rows={}; pairs={};
for rep=1:size(seeds,1)
    for bits=[12 16]
        % 两种 ADC 设置相同的输入折算噪声，抖动幅度随本器件 LSB 缩放。
        n=adc55_config(bits,beta,0,'both',1,project);
        n.p.noise_seed=seeds(rep,1); n.p.adc_dither_seeds=seeds(rep,2:3)';
        if bits==12, stream=adc55_stream(n); end
        for yOffset=[0 4]
            estimates=nan(3,2); publishable=false(3,1);
            for i=1:numel(rates)
                speed=rates(i);
                [c,~]=aperture_config(project,bits,beta,speed,[0 yOffset]);
                c.p.adc_noise_rms=n.p.adc_noise_rms;
                c.p.adc_dither_lsb_rms=n.p.adc_dither_lsb_rms;
                [a,stats]=adc55_fast_run(c,adc55_frame_kernel(c),stream,false);
                valid=all(a(:,5:8)==1,2);
                publishable(i)=all(valid) && stats.adc_clip_ticks==0 && stats.dac_clip_ticks==0;
                if publishable(i)
                    % 发布时刻相对于首帧；使用同一冻结频差标定及半开窗最小二乘斜率。
                    t=a(:,1)-a(1,1); angle=split_bias_angle(a(:,4),a(:,9),c.frame*c.Ts,cal,.05);
                    for w=1:size(windows,1)
                        use=t>=windows(w,1) & t<windows(w,2); x=t(use)-mean(t(use));
                        estimates(i,w)=1000*(x'*angle(use))/(x'*x);
                    end
                end
                err=estimates(i,:)-speed;
                rows{end+1}=struct('bits',bits,'gain',8+2*(bits==12),'rep',rep,...
                    'offset_eighths',[0 yOffset],'offset_ns',[0 yOffset]*c.Ts*1e9/8,...
                    'truth_mrad_s',speed,'adc_pin_noise_rms_V',n.p.adc_noise_rms,'dither_rms_V',c.adcStep*n.p.adc_dither_lsb_rms,...
                    'frames',size(a,1),'valid_frames',nnz(valid),'adc_clip_ticks',stats.adc_clip_ticks,...
                    'dac_clip_ticks',stats.dac_clip_ticks,'min_connected_margin_V',stats.min_margin_V,...
                    'rate_mrad_s',estimates(i,:),'error_mrad_s',err,'absolute_pass',abs(err)<=.25); %#ok<AGROW>
            end
            g=(estimates(3,:)-estimates(1,:))/.6;
            directions=estimates(3,:)>0 & estimates(1,:)<0;
            absolute=all(abs(estimates([1 3],:)-rates([1 3])')<=.25,1);
            pair=all(publishable([1 3])) & directions & absolute & abs(g-1)<=.05;
            zero=publishable(2) & abs(estimates(2,:))<=.25;
            pairs{end+1}=struct('bits',bits,'rep',rep,'offset_eighths',[0 yOffset],...
                'gain',g,'directions',directions,'absolute_pass',absolute,'pair_pass',pair,...
                'zero_speed_pass',zero,'all_three_pass',pair & zero); %#ok<AGROW>
        end
    end
end
assert(numel(rows)==24 && numel(pairs)==8);
report=struct('scope','two held-out PRNG seed sets, fixed Y aperture delay and prequantization additive disturbances',...
    'beta_deg',beta,'seeds_noiseX_ditherX_ditherY',seeds,'noise_input_rms_V',10e-6,'dither_rms_LSB',.5,...
    'duration_s',n.duration,'sample_rate_Hz',1/n.Ts,'windows_s',windows,'rows',[rows{:}],'pairs',[pairs{:}]);
fid=fopen(fullfile(folder,'aperture_joint_holdout.json'),'w','n','UTF-8');assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end
