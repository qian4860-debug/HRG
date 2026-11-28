function report=timing59_sweep(project,folder)
% 连续传播四段物理输入。正反两条镜像轨迹各自有独立整轨扰动，时序和初角复用相同种子组。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
angles=[39.375 50.625]; offsets=[0 0;0 8]; signs=[1 -1];
bank=[876127 1307059 2871271;923179 1521731 3373913; ...
      1146221 1744819 4157317;1371353 2011967 4501783];
models=cell(2,2); kernels=cell(2,2);
for a=1:2
    for o=1:2
        [models{a,o},kernels{a,o}]=timing59_setup(project,angles(a),offsets(o,:),bank(1,:),1);
    end
end
base=models{1,1}; dt=base.frame*base.Ts; rows={}; uniformDiff=0;
priorDir=fullfile(project,'research','adc_low_rate_ablation_20261127');
prev=jsondecode(fileread(fullfile(priorDir,'timing58_sweep.json')));
% 先用第58号原种子复查静止轨迹；使用可切换机电矩阵时，恒速前缀仍须逐帧一致。
i0=arrayfun(@(r)r.seed_group==1 && r.truth_mrad_s==0 && strcmp(r.arm,'both') && all(r.offset_16==0),prev.rows);
ref=prev.rows(i0);assert(isscalar(ref));ctrl=base;ctrl.duration=.48;
ctrl.p.noise_seed=ref.noise_seed;ctrl.p.adc_dither_seeds=ref.dither_seeds(:); stream=adc55_stream(ctrl);
K=kernels{1,1}; [fixed,~]=adc55_fast_run(ctrl,K(2),stream,false);
[same,~]=adc55_fast_run(ctrl,K,stream,false,2*ones(ctrl.plateauFrames,1));
assert(isequal(fixed,same));
ca=split_bias_angle(same(:,4),same(:,9),dt,ctrl.splitCalibration,.05);
historyError=max(abs(ca-ref.angle_rad(:)));assert(historyError<1e-10);
for rep=1:2
    for s=1:2
        seed=bank(2*(rep-1)+s,:); cfg=base;cfg.p.noise_seed=seed(1);cfg.p.adc_dither_seeds=seed(2:3)';
        stream=adc55_stream(cfg);
        order=[2 2+signs(s) 2-signs(s) 2]; index=repelem(order,cfg.plateauFrames);
        for a=1:2
            for o=1:2
                c=models{a,o}; c.p.noise_seed=seed(1);c.p.adc_dither_seeds=seed(2:3)';
                [obs,stats]=adc55_fast_run(c,kernels{a,o},stream,false,index);
                t=obs(:,1); valid=all(obs(:,[7 8 10])==1,2);
                angle=split_bias_angle(obs(:,4),obs(:,9),dt,c.splitCalibration,.05);
                [rate,ready]=timing59_rates(t,angle,valid,dt);
                if isempty(rows)
                    clock=t; stopAt=round(numel(t)*.61);
                    [short,rshort]=timing59_rates(t(1:stopAt),angle(1:stopAt),valid(1:stopAt),dt);
                    priorRate=rate(1:stopAt,:); assert(isequal(rshort,ready(1:stopAt,:)) && isequal(isnan(short),isnan(priorRate)));
                    prefixRateError=max(abs(short(rshort)-priorRate(rshort)));assert(prefixRateError<1e-8);
                    % 相同已发生激励、不同未来：用单一零速矩阵独立重算第一段；状态禁止看见后段输入。
                    prefix=c; prefix.duration=.48; first=adc55_fast_run(prefix,kernels{a,o}(2),stream,false);
                    uniformDiff=max(abs(first-obs(1:c.plateauFrames,:)),[],'all'); assert(uniformDiff==0);
                else
                    assert(isequal(t,clock));
                end
                rows{end+1}=struct('beta_deg',angles(a),'offset_16',offsets(o,:), ...
                    'rep',rep,'polarity',signs(s),'seeds',seed,'valid',valid,'angle_rad',angle, ...
                    'rate_mrad_s',rate,'adc_clip_ticks',stats.adc_clip_ticks,'dac_clip_ticks',stats.dac_clip_ticks, ...
                    'margin_V',stats.min_margin_V,'angle_diag_valid',sum(all(obs(:,5:6)==1,2))); %#ok<AGROW>
            end
        end
        fprintf('镜像试验：种子组%d，首阶跃方向%+d，累计%d条。\n',rep,signs(s),numel(rows));
    end
end
report=struct('fs_Hz',1/base.Ts,'dt_frame_s',dt,'duration_s',base.duration,'event_times_s',base.eventTime_s, ...
    'windows_s',[.08 .24],'dwell_s',.04,'absolute_limit_mrad_s',.25,'input_amplitude_mrad_s',.3, ...
    'replayed58_angle_max_delta_rad',historyError,'prefix_max_delta',uniformDiff, ...
    'prefix_rate_max_delta_mrad_s',prefixRateError,'time_s',clock,'rows',[rows{:}]);
fid=fopen(fullfile(folder,'timing59_sweep.json'),'w','n','UTF-8');assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));
end
