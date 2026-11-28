function report=timing58_native(project,folder)
% 从已归档的原生 Simulink 模型复放第 56 号留出第三组，检验同一角度记录的四种拟合时窗。
% 每条轨迹使用原始负/零/正各自独立的噪声与抖动种子。输入配置由 SimulationInput 临时覆盖。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
archive=fullfile(project,'research','adc_timing_calibration_20261126');
obsDir=fullfile(project,'research','three_angle_observation_20261115');
addpath(archive,obsDir);
holdout=jsondecode(fileread(fullfile(archive,'timing56_holdout.json')));
split=jsondecode(fileread(fullfile(obsDir,'split_bias_verification.json')));
bias=split.modes(strcmp({split.modes.mode},'tdm_shared')).calibration_rad_s;
windows=[.02 .06;.16 .24;.16 .40;.32 .40];
model='hrg_timing_calibration_native';
source=fullfile(archive,[model '.slx']); previouslyLoaded=bdIsLoaded(model);
if previouslyLoaded
    assert(strcmpi(get_param(model,'FileName'),source) && strcmp(get_param(model,'Dirty'),'off'), ...
        '请关闭同名或本地已编辑模型，然后用归档副本重放。');
else
    load_system(source);
end
cleanup=onCleanup(@()closeIfOpened(model,previouslyLoaded)); %#ok<NASGU>
rates=[-.3,0,.3]; bits=16; beta=39.375; off=[0 8];
frozen=timing56_estimate(timing56_reference_capture(bits,off/(16*5440000),560071));
assert(frozen.ok);
rows=cell(1,3);
for k=1:numel(rates)
    v=rates(k);
    % 回读旧回执的冻结种子和时差，不向控制器注入旧角度、速率评分或拟合系数。
    select=arrayfun(@(r)r.bits==bits && r.beta_deg==beta && isequal(r.offset_16(:)',off) && ...
        r.calibrated && r.permutation==3 && r.truth_mrad_s==v,holdout.rows);
    prior=holdout.rows(select);
    assert(isscalar(prior) && isequal(prior.ref_delay_s(:),frozen.delay_s(:)));
    c=timing56_config(project,bits,beta,v,off);
    c.duration=.48; c.logDecimation=1;
    c.p.noise_seed=prior.noise_seed; c.p.adc_dither_seeds=prior.dither_seeds(:);
    c.refOK=frozen.ok; c.timingIQ=timing56_rotation(c.w,frozen.delay_s);
    c.firstSamplePickoff=c.pickoff; % Y 只含正偏移；守护拍也按同一等效投影采样。
    in=Simulink.SimulationInput(model);
    in=in.setVariable('c',c,'Workspace',model);
    in=in.setModelParameter('SaveTime','off','SignalLogging','off');
    out=sim(in);
    f=out.angleCandidates;
    % 第20、22列分别是 ADC 流水输出的削顶位、DAC 驱动削顶位。整轨逐拍计数并检查帧质量。
    ticks=size(out.trace,1); adcClips=nnz(out.trace(:,20)); dacClips=nnz(out.trace(:,22));
    assert(ticks==round(c.duration/c.Ts)+1);
    flags=f(:,[5:8 10]); valid=all(flags==1,2);
    assert(size(f,1)==816 && all(diff(f(:,1))>0));
    t=f(:,1)-f(1,1); omega=nan(1,4); angle=nan(size(t)); nWin=zeros(1,4);
    if all(valid) && adcClips==0 && dacClips==0
        angle=split_bias_angle(f(:,4),f(:,9),c.frame*c.Ts,bias,.05);
        for q=1:size(windows,1)
            keep=t>=windows(q,1) & t<windows(q,2);
            nWin(q)=nnz(keep); dt=t(keep)-mean(t(keep));
            omega(q)=1000*(dt'*angle(keep))/(dt'*dt);
        end
    end
    rows{k}=struct('truth_mrad_s',v,'noise_seed',c.p.noise_seed,'dither_seeds',c.p.adc_dither_seeds(:)', ...
        'frames',size(f,1),'valid_frames',nnz(valid),'ticks',ticks,'adc_clip_ticks',adcClips, ...
        'dac_clip_ticks',dacClips,'frames_in_window',nWin,'rate_mrad_s',omega,'error_mrad_s',omega-v, ...
        'frame_time_s',t,'angle_rad',angle,'frame_flags',logical(flags), ...
        'minus_56_fast_mrad_s',omega(1:2)-prior.rate_mrad_s(:)');
    fprintf('Native %.1f: %d/%d frames, %d/%d clips. Outputs: %.7g %.7g %.7g %.7g\n', ...
        v,nnz(valid),size(f,1),adcClips,dacClips,omega);
    clear out f
end
negative=rows{1}.rate_mrad_s; zero=rows{2}.rate_mrad_s; positive=rows{3}.rate_mrad_s;
g=(positive-negative)/.6; signs=negative<0 & positive>0;
absolute=abs(negative+.3)<=.25 & abs(positive-.3)<=.25;
pairPass=signs & absolute & abs(g-1)<=.05; zeroPass=abs(zero)<=.25;
pair=struct('gain',g,'directions_pass',signs,'both_absolute_pass',absolute, ...
    'zero_pass',zeroPass,'pair_pass',pairPass,'all_three_pass',pairPass & zeroPass);
report=struct('model',model,'bits',bits,'gain',8,'beta_deg',beta,'offset_16',off,'duration_s',.48, ...
    'permutation_56',3,'ref_delay_s',frozen.delay_s,'trace_decimation',1,'windows_s',windows, ...
    'frame_flag_columns',{{'mechanical_valid','clean_cv_valid','quantized_valid','published','body_valid'}}, ...
    'rows',[rows{:}],'pair',pair);
fid=fopen(fullfile(folder,'timing58_native.json'),'w','n','UTF-8'); assert(fid>=0);
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));
end

function closeIfOpened(model,previouslyLoaded)
% 只关闭由本次重放打开的模型，调用方已打开的干净原生模型继续保留。
if ~previouslyLoaded && bdIsLoaded(model), close_system(model,0); end
end
