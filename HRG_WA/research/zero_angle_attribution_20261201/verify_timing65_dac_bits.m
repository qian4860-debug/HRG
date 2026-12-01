function verify_timing65_dac_bits(project,folder)
% 探索性 DAC 精度对照。ADC 保持 16 位，四个 DAC 步长共用电压上下限、时钟、门限及噪声序列。
% 记录每帧数字四倍角，供独立程序重建机体角、三窗估计、方向和正负弱速配对增益。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(folder,'timing65_protocol.json')));
old=jsondecode(fileread(fullfile(folder,'timing65_holdout.json')));
cal=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
dt=1/s.frame_rate_Hz;freq=.05;bitsList=[14 15 16 18];rows={};t=[];
for rep=1:size(s.holdout_seeds,1)
    seed=s.holdout_seeds(rep,:);
    for beta=s.holdout_angles_deg(:)'
        for speed=s.holdout_speeds_mrad_s(:)'
            [base,K]=timing65_setup(project,s,beta,freq,speed,seed);
            if isempty(t)
                assert(abs(1/base.Ts-5440000)<1e-6 && base.adcStep==2/65536);
            end
            if ~exist('stream','var'),stream=adc55_stream(base);end
            idx=find([old.rows.rep]==rep & [old.rows.beta_deg]==beta & [old.rows.speed_mrad_s]==speed);
            assert(isscalar(idx));prior=old.rows(idx);
            for bits=bitsList
                c=base;c.dacStep=base.dacStep/2^(bits-14);c.p.dac_bits=bits;
                [f,st]=adc55_fast_run(c,K,stream,false);
                good=all(f(:,[5:8 10])==1,2);assert(all(good) && ~st.adc_clip_ticks && ~st.dac_clip_ticks);
                if isempty(t),t=f(:,1);else,assert(isequal(t,f(:,1)));end
                % 用原五电极 50 mHz 校准积分。两种方向窗均沿用第62号原始状态门。
                az=f(:,4);angle=split_bias_angle(az,f(:,9),dt,c.splitCalibration,freq);
                [rates,ready]=timing59_rates(t,angle,good,dt,s.windows_s(:)');
                [v,d]=timing62_release(rates,ready,cal.D(:)',cal.Z);
                assert(isequaln(v,rates(:,2)));
                means=zeros(4,3);positive=zeros(4,4);negative=positive;
                for e=1:4
                    use=s.epoch_starts_frame0(e)+1:s.epoch_stops_frame0_exclusive(e);
                    assert(all(ready(use,:),'all'));means(e,:)=mean(rates(use,:),1);
                    positive(e,:)=sum(d(use,:)>0);negative(e,:)=sum(d(use,:)<0);
                end
                if bits==14
                    % 原留出包保存全部三个角度节点、积分角、门控计数和电压余量。
                    delta=abs(f(:,[2 3 4 9])-prior.obs);assert(max(delta,[],'all')<1e-13);
                    assert(max(abs(means-prior.means_mrad_s(:,:,3)),[],'all')<1e-11);
                    assert(isequal(positive,prior.positive(:,1:4)) && isequal(negative,prior.negative(:,1:4)));
                    assert(abs(st.min_margin_V-prior.min_margin_V)<1e-13);
                end
                rows{end+1}=struct('dac_bits',bits,'rep',rep,'beta_deg',beta,'speed_mrad_s',speed, ...
                    'seeds',seed,'az4',az,'B',c.B,'adc_step_V',c.adcStep,'dac_step_V',c.dacStep, ...
                    'rails_V',[c.adcMin c.adcMax c.dacMin c.dacMax],'min_margin_V',st.min_margin_V, ...
                    'noise_V',c.p.adc_noise_rms,'dither_LSB',c.p.adc_dither_lsb_rms,'valid',nnz(good), ...
                    'clip_ticks',[st.adc_clip_ticks st.dac_clip_ticks],'means',means,'positive',positive,'negative',negative); %#ok<AGROW>
            end
        end
        fprintf('DAC bits paired seed %d beta %.5f, %d trajectories.\n',rep,beta,numel(rows));
    end
    clear stream
end
temp=[tempname(folder) '.json'];fid=fopen(temp,'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('revision',s.revision,'t',t,'rows',[rows{:}])));clear guard
[ok,msg]=movefile(temp,fullfile(folder,'timing65_dac_bits.json'),'f');assert(ok,msg);
end
