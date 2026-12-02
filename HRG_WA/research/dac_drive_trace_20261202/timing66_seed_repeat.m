function timing66_seed_repeat(project,folder)
% 追加两个扰动种子组，辨别主试验的方向差是否只出现在最初选定的一条扰动记录。
% 两位宽共享前端噪声、ADC 抖动及电压轨。沿用两个初角与原门限，不重新拟合。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
prior=fullfile(project,'research','zero_angle_attribution_20261201');addpath(prior,'-end');
s=jsondecode(fileread(fullfile(prior,'timing65_protocol.json')));
cal=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
seeds=[96125217 97190933 98334407;100770631 101208769 102519413];
angles=[32.578125 57.421875];speeds=[0 .01 -.01];rows={};dt=1/s.frame_rate_Hz;
for j=1:size(seeds,1)
    for beta=angles
        for speed=speeds
            [base,K]=timing65_setup(project,s,beta,.05,speed,seeds(j,:));
            if ~exist('stream','var'),stream=adc55_stream(base);end
            for bits=[14 16]
                c=base;c.p.dac_bits=bits;c.dacStep=base.dacStep/2^(bits-14);
                [f,st]=adc55_fast_run(c,K,stream,false);
                valid=all(f(:,[5:8 10])==1,2);
                assert(all(valid) && ~st.adc_clip_ticks && ~st.dac_clip_ticks && numel(valid)==6800);
                a=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
                [r,ready]=timing59_rates(f(:,1),a,valid,dt,s.windows_s(:)');
                [~,states]=timing62_release(r,ready,cal.D(:)',cal.Z);
                % 末1秒与1到4秒两个已使用的口径都保留。每轨的四倍角可供独立验算。
                epochs={5101:6800,1701:6800};counts=zeros(2,3);means=zeros(2,2);
                for e=1:2
                    ix=epochs{e};assert(all(ready(ix,:),'all'));v=states(ix,2);
                    counts(e,:)=[sum(v<0),sum(v==0),sum(v>0)];means(e,:)=mean(r(ix,2:3),1);
                end
                rows{end+1}=struct('rep',j,'seeds',seeds(j,:),'beta_deg',beta,'truth_mrad_s',speed, ...
                    'bits',bits,'phase_rad',f(:,4),'counts_negative_pending_positive',counts, ...
                    'mean_240_480_mrad_s',means,'valid_frames',sum(valid),'clip_ticks',[st.adc_clip_ticks st.dac_clip_ticks]); %#ok<AGROW>
            end
        end
    end
    clear stream
end
tmp=[tempname(folder) '.json'];fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('seeds',seeds,'rows',[rows{:}])));
clear guard;[ok,message]=movefile(tmp,fullfile(folder,'timing66_seed_repeat.json'),'f');assert(ok,message);
fprintf('Seed repeat: %d trajectories with %d frames each.\n',numel(rows),s.frames);
end
