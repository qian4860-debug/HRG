function timing68_sweep(project,folder,reps)
% 五电极分时闭环驱动精度试验。可按种子分组并行，各组生成独立可复算的相位与记分回执。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    reps (1,:) double=1:4
end
addpath(fullfile(project,'research','zero_angle_attribution_20261201'),'-end');
p=jsondecode(fileread(fullfile(folder,'timing68_protocol.json')));
s=jsondecode(fileread(fullfile(project,'research','zero_angle_attribution_20261201','timing65_protocol.json')));
cal=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
pattern=lfsr_pattern;exact=2*cos(2*pi/p.drive_ticks);shift=2-2^-14-2^-20;
for rep=reps
    cfgSeeds=p.seed_rows(rep,:);angles=p.archived_angles_deg;if rep==4,angles=p.extra_angles_deg;end
    rows={};dt=1/1700;
    for beta=angles(:)'
        for truth=p.truth_mrad_s(:)'
            [c,K]=timing65_setup(project,s,beta,p.split_Hz,truth,cfgSeeds);
            assert(nargin('adc55_fast_run')>=7,'需要本试验配套的可选 DAC 帧核接口。');
            if ~exist('stream','var'),stream=adc55_stream(c);end
            for i=1:numel(p.arms)
                name=p.arms{i};bits=12;
                if strcmp(name,'static14'),bits=14;elseif strcmp(name,'static16'),bits=16;end
                cfg=c;cfg.p.dac_bits=bits;cfg.dacStep=1/2^bits;
                % 统一沿用第66号模拟电压轨，并同时施加各档可表示的有符号码范围。
                arm=struct('step',cfg.dacStep,'low_code',max(-2^(bits-1),ceil(c.dacMin/cfg.dacStep)), ...
                    'high_code',min(2^(bits-1)-1,floor(c.dacMax/cfg.dacStep)), ...
                    'shape',startsWith(name,'ef'),'dither',endsWith(name,'dither'),'pattern',pattern, ...
                    'offsets',mod([cfgSeeds(1) cfgSeeds(2)],numel(pattern)), ...
                    'coefficient',exact,'project',(2/c.n)*K.drive');
                if contains(name,'shift'),arm.coefficient=shift;end
                [f,st]=adc55_fast_run(cfg,K,stream,false,ones(s.frames,1),false,@(r,z)timing68_quantize(r,z,arm));
                valid=all(f(:,[5:8 10])==1,2);assert(all(valid) && ~st.adc_clip_ticks && ~st.dac_clip_ticks);
                a=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,p.split_Hz);
                [rates,ready]=timing59_rates(f(:,1),a,valid,dt,s.windows_s(:)');
                [~,states]=timing62_release(rates,ready,cal.D(:)',cal.Z);
                epochs={5101:6800,1701:6800};counts=zeros(2,3);avg=zeros(2,2);
                for m=1:2
                    ix=epochs{m};v=states(ix,2);counts(m,:)=[nnz(v<0) nnz(v==0) nnz(v>0)];
                    avg(m,:)=mean(rates(ix,2:3),1);
                end
                q=st.drive_quantizer;assert(q.frames==6800 && q.clipped_samples==0);
                rows{end+1}=struct('beta_deg',beta,'truth',truth,'arm',name,'bits',bits, ...
                    'phase_rad',f(:,4),'counts',counts,'means_mrad_s',avg, ...
                    'carrier_error_axis_RMS_uV',1e6*sqrt(q.carrier_sum_sq_V2/(2*q.frames)), ...
                    'coherent_carrier_IQ_uV',1e6*q.carrier_sum_V/q.frames, ...
                    'broadband_drive_RMS_uV',1e6*sqrt(q.sample_sum_sq_V2/(2*c.n*q.frames)), ...
                    'overrange_count',[st.adc_clip_ticks st.dac_clip_ticks q.clipped_samples], ...
                    'peak_state_LSB',q.peak_error_state_LSB); %#ok<AGROW>
            end
            fprintf('Drive comparison seed %d angle %.5f truth %+.3f complete.\n',rep,beta,truth);
        end
    end
    clear stream
    result=struct('rep',rep,'seeds',cfgSeeds,'B',c.B,'weights',c.splitCalibration(:,2),'D',cal.D,'Z',cal.Z, ...
        'exact',exact,'shift',shift,'shift_zero_Hz',p.physical_clock_Hz*acos(shift/2)/(2*pi),'rows',[rows{:}]);
    name=sprintf('timing68_rep%d.json',rep);tmp=[tempname(folder) '.json'];
    fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);guard=onCleanup(@()fclose(fid));
    fprintf(fid,'%s\n',jsonencode(result));clear guard
    [ok,message]=movefile(tmp,fullfile(folder,name),'f');assert(ok,message);
end
end

function v=lfsr_pattern
% 16位 Galois 最大长度序列；初态1，0xB400反馈抽头，检查首次回到初态的周期。
v=zeros(65535,1);x=uint16(1);
for i=1:numel(v)
    bit=bitand(x,uint16(1));v(i)=2*double(bit)-1;x=bitshift(x,-1);
    if bit,x=bitxor(x,uint16(46080));end
    assert(x~=1 || i==numel(v));
end
assert(x==1);
end
