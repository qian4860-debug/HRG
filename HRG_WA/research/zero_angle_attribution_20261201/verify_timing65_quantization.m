function verify_timing65_quantization(project,folder)
% 探索性配对复核。无随机扰动时单独细化每个量化器的步长，同时保持原电压上下限和机电反馈系数。
% 32位仅作接近连续量化的数值对照。原始步长与有效量化位数随回执存档。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(folder,'timing65_protocol.json')));rows={};dt=1/s.frame_rate_Hz;
for split=[0 .05]
    for beta=[34.21875 55.78125]
        [base,K]=timing65_setup(project,s,beta,split,0,s.paired_seeds(1,:));
        for adc=[16 32]
            for dac=[14 32]
                c=base;c.p.adc_noise_rms=0;c.p.adc_dither_lsb_rms=0;
                c.adcStep=base.adcStep/2^(adc-16);c.dacStep=base.dacStep/2^(dac-14);
                [f,st]=adc55_fast_run(c,K,[],false);ok=all(f(:,[5:8 10])==1,2);
                assert(all(ok) && ~st.adc_clip_ticks && ~st.dac_clip_ticks);
                corrected=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,split);
                rates=timing59_rates(f(:,1),corrected,ok,dt,s.windows_s(:)');
                avg=zeros(4,3);
                for e=1:4
                    ix=(s.epoch_starts_frame0(e)+1):s.epoch_stops_frame0_exclusive(e);avg(e,:)=mean(rates(ix,:),1);
                end
                rows{end+1}=struct('split_Hz',split,'beta_deg',beta,'adc_bits',adc,'dac_bits',dac, ...
                    'steps_V',[c.adcStep c.dacStep],'rail_limits_V',[c.adcMin c.adcMax c.dacMin c.dacMax], ...
                    'obs',f(:,[2 3 4 9]),'B',c.B,'clip_ticks',[st.adc_clip_ticks st.dac_clip_ticks],'means_mrad_s',avg); %#ok<AGROW>
            end
        end
    end
end
fid=fopen(fullfile(folder,'timing65_quantization.json'),'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('revision',s.revision,'rows',[rows{:}]))); %#ok<NASGU>
end
