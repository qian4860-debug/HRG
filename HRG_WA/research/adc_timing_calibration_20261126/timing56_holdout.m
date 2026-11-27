function report=timing56_holdout(project,folder,methodDir,refDir,fastDir)
% 新驻波角盲测。三种真值各遇到三种新整轨扰动，每轮正负种子不同。
% 输入、偏移和正负真值只用于夹具/评分；相位标定复用主试验的固定参考记录设置。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    methodDir (1,:) char=fileparts(mfilename('fullpath'))
    refDir (1,:) char=methodDir
    fastDir (1,:) char=fullfile(project,'research','adc_robustness_20261123')
end
addpath(fastDir,fullfile(project,'research','three_angle_observation_20261115'));
addpath(methodDir,refDir);
base=jsondecode(fileread(fullfile(project,'research','three_angle_observation_20261115','split_bias_verification.json')));
biasCalibration=base.modes(strcmp({base.modes.mode},'tdm_shared')).calibration_rad_s;
seeds=[140009,631113,941177;180043,331117,581227;230003,251147,781163];
beta=39.375; rates=[-.3,0,.3]; window=[.02 .06;.16 .24];
fs=5440000; offsets=[0 0;0 8]; refSeed=560071;
streams=cell(1,3);
for seed=1:3
    c=timing56_config(project,12,beta,0,[0 0]);
    c.p.noise_seed=seeds(seed,1); c.p.adc_dither_seeds=seeds(seed,2:3)';
    streams{seed}=adc55_stream(c);
end
rows={}; calibrations={};
for bits=[12,16]
    for offsetIndex=1:size(offsets,1)
        off=offsets(offsetIndex,:);
        % 用主试验同一份确定性参考估计；真值、角度和采样噪声均不流入估计器。
        frozen=timing56_estimate(timing56_reference_capture(bits,off/(16*fs),refSeed));
        calibrations{end+1}=struct('bits',bits,'offset_16',off,'ref_seed',refSeed,'calibration',frozen); %#ok<AGROW>
        for i=1:numel(rates)
            speed=rates(i);
            c=timing56_config(project,bits,beta,speed,off); K=adc55_frame_kernel(c);
            for permutation=1:3
                seed=mod(i+permutation-2,3)+1;
                c.p.noise_seed=seeds(seed,1);c.p.adc_dither_seeds=seeds(seed,2:3)';
                for corrected=[false,true]
                    r=struct('bits',bits,'beta_deg',beta,'offset_16',off,'truth_mrad_s',speed,...
                        'calibrated',corrected,'ref_ok',frozen.ok,'ref_delay_s',frozen.delay_s,...
                        'noise_seed',c.p.noise_seed,'dither_seeds',c.p.adc_dither_seeds(:)',...
                        'permutation',permutation,'frames',0,'valid_frames',0,'adc_clip_ticks',0,'dac_clip_ticks',0,...
                        'min_margin_V',NaN,'rate_mrad_s',[NaN NaN],'error_mrad_s',[NaN NaN]);
                    if ~corrected || frozen.ok
                        % 每次从未校准的核出发，避免上一个置换或干预留下旋转。
                        cur=K;
                        if corrected,cur.adcDetect=c.detect*timing56_rotation(c.w,frozen.delay_s);end
                        [a,stat]=adc55_fast_run(c,cur,streams{seed},false);
                        r.frames=size(a,1); valid=all(a(:,5:8)==1,2); r.valid_frames=nnz(valid);
                        r.adc_clip_ticks=stat.adc_clip_ticks;r.dac_clip_ticks=stat.dac_clip_ticks;
                        r.min_margin_V=stat.min_margin_V;
                        if all(valid) && ~r.adc_clip_ticks && ~r.dac_clip_ticks
                            t=a(:,1)-a(1,1);
                            angle=split_bias_angle(a(:,4),a(:,9),c.frame*c.Ts,biasCalibration,.05);
                            for j=1:2
                                ix=t>=window(j,1) & t<window(j,2); x=t(ix)-mean(t(ix));
                                r.rate_mrad_s(j)=1e3*(x'*angle(ix))/(x'*x);
                            end
                            r.error_mrad_s=r.rate_mrad_s-speed;
                        end
                    end
                    rows{end+1}=r; %#ok<AGROW>
                end
            end
        end
        fprintf('留出组 %d 位，偏移 %g/%g，累计 %d 条\n',bits,off,numel(rows));
    end
end
assert(numel(rows)==72 && numel(calibrations)==4);
report=struct('scope','held-out initial azimuth and three new noise/dither streams; paired across interventions',...
    'sample_rate_Hz',fs,'duration_s',.24,'windows_s',window,'noise_input_rms_V',1e-5,'dither_rms_LSB',.5,...
    'ref_seed',refSeed,'seed_bank_noiseX_ditherX_ditherY',seeds,'calibrations',[calibrations{:}],'rows',[rows{:}]);
fid=fopen(fullfile(folder,'timing56_holdout.json'),'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end
