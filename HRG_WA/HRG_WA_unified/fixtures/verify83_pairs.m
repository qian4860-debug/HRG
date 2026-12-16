function report=verify83_pairs(project,cache,outfile)
% 独立核验第83号四臂数据与到达接口。检查原始记录，不读估计器或分类结果。
if nargin<1||isempty(project),project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA83_pairs');end
if nargin<3,outfile=fullfile(fileparts(mfilename('fullpath')),'pair83_evidence.json');end
n=20400;fs=1700;first=5312;reset=12537;width=425;delays=[0 1 20];
tick=(0:n-1)';ep=(212:width:n-1)';idx=ep(2:end);
e1=first+width; e2=reset+width;
fields={'refStrobe','refSeq','refT0','refT1','refValidIn','sourceStatus','fRef'};
angles=[9.125 10.6 15 30.375 9.375 55.6 60 19.125];pol=[0 1 -1];
report=struct('experiment',83,'scope','MATLAB 26-state TDM closed-loop fixtures, synthetic only', ...
    'fs_Hz',fs,'frames',n,'cache_rows',48,'physical_runs',144,'physical_frames',n*144,...
    'pulse_edges_ticks_0based',[first e1;reset e2],'step_edges_ticks_0based',[first reset],...
    'phase_step_ticks_0based',[e1 e2],'phase_step_abs_mrad',1.5*2*pi*width/fs,...
    'endpoint_noise_sigma_rad',30e-6,'adc_noise_sigma_V',20e-6,'drift_mHz_s',[.5 -.5],...
    'arrival_delay_frames',delays,'reference_fields',{fields},'reference_packets_per_run',47,...
    'compared_pairs_with_delay',48*numel(delays),'compared_frames',48*numel(delays)*n,...
    'payload_format','SHA-256, little endian binary64, MATLAB column order: data, split, endpoint, phases');
[~,~,endian]=computer;
assert(strcmp(endian,'L'),'证据 SHA-256 格式要求小端浮点环境');
maxPhaseError=0; maxFreqError=0; maxEndpointError=0;
for row=1:48
    v=load(fullfile(cache,sprintf('pair83_%02d.mat',row)));
    m=v.m;group=ceil(row/12);rise=1-2*double(row>24);
    assert(m.group==group && m.dev==logical(mod(group,2)) && m.dr==rise);
    assert(m.angle==angles(1+mod(floor((row-1)/3),8)) && m.pol==pol(1+mod(row-1,3)));
    assert(isequal(m.seed,830000+100*group+[1 2 3]) && m.phaseSeed==830000+100*group+99);
    assert(m.frames==n && m.fs==fs && m.stateCount==26 && all(m.valid==n) && ~any(m.clips(:)));
    assert(isequal(v.endpoint,ep) && all(isfinite(v.data(:))));
    amp=1.5*rise;
    expectedPulse=amp*(double(tick>=first & tick<e1)-double(tick>=reset & tick<e2));
    expectedStep=amp*double(tick>=first & tick<reset);
    % 由整数 tick 重新构造标称温漂和区间相位，无需调用生成器的核选择函数。
    base=49.5+rise*(46.5+floor((tick+425)/850)/4-49.5);
    assert(isequal(v.split,[base base+expectedPulse base+expectedStep]));
    stream=RandStream('mt19937ar','Seed',m.phaseSeed);
    noise=30e-6*randn(stream,numel(ep),1);
    ph=[zeros(1,3);cumsum(v.split,1)]*2*pi/(1000*fs);
    independent=ph(ep+1,:)+noise;
    independent(:,4)=independent(:,1)+2*pi*amp*width/(1000*fs)*double(ep>=e1 & ep<e2);
    errPhase=max(abs(v.phases-independent),[],'all');
    assert(errPhase<2e-14 && isequal(v.phases(:,2),v.phases(:,4)));
    maxPhaseError=max(maxPhaseError,errPhase);
    assert(isequal(v.data(1:first,:,1),v.data(1:first,:,2),v.data(1:first,:,3)));
    assert(isequal(v.data(1:e1,:,2),v.data(1:e1,:,3)));
    % 真实脉冲与持续阶跃最初一窗相同，之后必须有物理差异。相位异常沿用标称物理轨迹。
    assert(~isequal(v.data(first+1:e1,:,1),v.data(first+1:e1,:,2)));
    assert(~isequal(v.data(e1+1:end,:,2),v.data(e1+1:end,:,3)));
    for delay=delays
        a=case83_pair(project,cache,row,'pulse',delay);
        b=case83_pair(project,cache,row,'phase',delay);
        c=case83_pair(project,cache,row,'clean',delay);
        d=case83_pair(project,cache,row,'step',delay);
        for j=1:numel(fields)
            key=fields{j};
            assert(isequal(a.(key),b.(key)),'第%d行延迟%d，参考字段%s不等',row,delay,key);
        end
        arrivals=idx+delay+1;
        assert(isequal(find(a.refStrobe),arrivals) && isequal(a.refSeq(arrivals),(1:47)'));
        assert(isequal(a.refT0(arrivals),ep(1:end-1)) && isequal(a.refT1(arrivals),idx));
        assert(isequal(c.az,b.az) && isequal(c.s3,b.s3) && isequal(c.phi2,b.phi2));
        assert(isequal(a.splitTrue_mHz-c.splitTrue_mHz,expectedPulse));
        assert(isequal(d.splitTrue_mHz-c.splitTrue_mHz,expectedStep));
        assert(isequal(b.splitTrue_mHz,c.splitTrue_mHz));
        observedPulse=a.fRef(arrivals)-c.fRef(arrivals);
        observedStep=d.fRef(arrivals)-c.fRef(arrivals);
        errPulse=max(abs(observedPulse-amp*(double(idx==e1)-double(idx==e2))));
        errStep=max(abs(observedStep-amp*double(idx>first & idx<=reset)));
        assert(max(errPulse,errStep)<1e-10);
        maxFreqError=max([maxFreqError errPulse errStep]);
        errEp=max(abs(a.fRef(arrivals)-diff(independent(:,2))*1e3*fs/(2*pi*width)));
        assert(errEp<1e-10); maxEndpointError=max(maxEndpointError,errEp);
    end
    % 仅描述配对轨迹差异，不能用反事实信号做判决。
    signal=v.data(:,:,2)-v.data(:,:,1);
    signal(:,[1 3])=atan2(sin(signal(:,[1 3])),cos(signal(:,[1 3])));
    rms1=sqrt(mean(signal(first+1:e1,:).^2,1));
    rms2=sqrt(mean(signal(reset+1:e2,:).^2,1));
    payload=[v.data(:);v.split(:);v.endpoint(:);v.phases(:)];
    rows(row)=struct('row',row,'development',m.dev,'ramp_sign',rise,'angle_deg',m.angle,...
        'motion_polarity',m.pol,'adc_seed',m.seed(1),'phase_seed',m.phaseSeed,...
        'payload_sha256',sha256(typecast(payload,'uint8')),...
        'first_event_rms_az_s3_phi2',rms1,'second_event_rms_az_s3_phi2',rms2); %#ok<AGROW>
end
report.max_phase_reconstruction_error_rad=maxPhaseError;
report.max_packet_reconstruction_error_mHz=maxEndpointError;
report.max_event_delta_error_mHz=maxFreqError;
report.reference_mismatches=0;
report.common_history_mismatches=0;
report.clips=0; report.invalid_physical_frames=0;
report.rows=rows;
if ~isempty(outfile)
    f=fopen(outfile,'w','n','UTF-8'); assert(f>=0);
    done=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
fprintf('Pair83 checked: 144 physical runs, %d identical reference pairs, %d compared frames.\n',...
    report.compared_pairs_with_delay,report.compared_frames);
end

function s=sha256(bytes)
md=java.security.MessageDigest.getInstance('SHA-256');
md.update(typecast(bytes,'int8'));
s=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
end
