function archive=timing61_calibrate(project,folder)
% 专用静止记录估计长窗幅值噪声和双窗差值噪声。留下全部帧，允许逐帧独立复算分位数。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(fileparts(mfilename('fullpath')),'timing61_protocol.json')));q=s.calibration;
rows={};noise=[];dt=1/s.frame_rate_Hz;
for a=1:numel(q.angles_deg)
    for o=1:size(s.offset_16,1)
        [c,K]=timing61_physics(project,s,q.angles_deg(a),s.offset_16(o,:),'calibration');
        for rep=1:q.repetitions
            k=(a-1)*q.repetitions+rep;
            seeds=q.seeds_base(:)'+k*q.seed_stride(:)';c.p.noise_seed=seeds(1);c.p.adc_dither_seeds=seeds(2:3)';
            stream=adc55_stream(c);[f,stats]=adc55_fast_run(c,K,stream,false);clear stream
            valid=all(f(:,[7 8 10])==1,2);angle=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
            [pair,ready]=timing59_rates(f(:,1),angle,valid,dt);use=(1:size(f,1))'>q.skip_frames;
            assert(size(f,1)==q.frames && all(ready(use,:),'all') && stats.adc_clip_ticks==0 && stats.dac_clip_ticks==0);
            noise=[noise;abs(pair(use,1)-pair(use,2)) abs(pair(use,2))]; %#ok<AGROW>
            rows{end+1}=struct('beta_deg',q.angles_deg(a),'offset_16',s.offset_16(o,:),'rep',rep, ...
                'seeds',seeds,'angle_rad',angle,'valid',valid,'rates_mrad_s',pair); %#ok<AGROW>
        end
    end
end
rank=ceil(q.quantile*size(noise,1));sorted=sort(noise,1);limits=sorted(rank,:);
archive=struct('revision',s.revision,'time_s',f(:,1),'retained_frames',size(noise,1),'rank',rank, ...
    'limits_mrad_s',limits,'rows',[rows{:}]);
fid=fopen(fullfile(folder,'timing61_calibration.json'),'w','n','UTF-8');assert(fid>=0);guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(archive));fprintf('STATIONARY rank %d/%d: D=%.8g, Z=%.8g mrad/s\n',rank,size(noise,1),limits);
end
