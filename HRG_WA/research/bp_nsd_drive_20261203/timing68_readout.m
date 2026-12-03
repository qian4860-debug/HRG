function timing68_readout(project,folder)
% 固定第68号静态16位DAC/ADC闭环轨迹，从量化前观测分层复算方向。所有旁路均不回写控制器。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
research=fullfile(project,'research');prior=fullfile(research,'zero_angle_attribution_20261201');
addpath(prior,'-end');
s=jsondecode(fileread(fullfile(prior,'timing65_protocol.json')));
p=jsondecode(fileread(fullfile(folder,'timing68_protocol.json')));
events=jsondecode(fileread(fullfile(research,'feedback_episode_replay_20261202','timing67_protocol.json')));
labels={'clean','noise','noise_dither','rounded','digital','no_noise','no_dither','round_only'};
rows={};maxPhase=0;
for rep=1:4
    archive=jsondecode(fileread(fullfile(folder,sprintf('timing68_rep%d.json',rep))));
    entries=archive.rows(strcmp({archive.rows.arm},'static16'));
    for item=entries(:)'
        [c,K]=timing65_setup(project,s,item.beta_deg,p.split_Hz,item.truth,p.seed_rows(rep,:));
        c.p.dac_bits=16;c.dacStep=2^-16;
        if ~exist('stream','var'),stream=adc55_stream(c);end
        [f,st,codes]=adc55_fast_run(c,K,stream,true,ones(p.frames,1),true);
        assert(~st.adc_clip_ticks && ~st.dac_clip_ticks && all(f(:,[5:8 10])==1,'all'));
        assert(max(abs(f(:,4)-item.phase_rad(:)))<1e-13);
        % 用实际有效窗的物理拍重新生成扰动。反减后以原干净 C/V 四倍角作逐帧交叉检查。
        phases=zeros(p.frames,numel(labels));clips=zeros(1,3);peak=zeros(1,2);
        spans=[1 1.6 1/.8];step=spans/2^14;
        for j=1:p.frames
            ix=(j-1)*c.n+(1:c.n);t=(j-1)*c.frame+(c.validStart+1:c.validEnd);
            input=codes.adc_input_V(ix,:);rounded=codes.adc(ix,:)*c.adcStep;
            noise=c.p.adc_noise_rms*stream(t,1:2);
            dither=c.p.adc_dither_lsb_rms*c.adcStep*stream(t,3:4);
            clean=input-dither-noise;
            % 量程只检查基线所见输入。三列依次为1 Vpp、1.6 Vpp和1 Vpp前置0.8倍。
            peak=max(peak,max(abs(input),[],1));
            for m=1:3
                clips(m)=clips(m)+nnz(any(input < -spans(m)/2 | input > spans(m)/2-step(m),2));
            end
            data=[clean input-dither input rounded rounded c.adcStep*round([clean+dither input-dither clean]/c.adcStep)];
            iq=reshape(permute(reshape(data'*K.sense,2,[],2),[1 3 2]),4,[]);
            v=c.detect*(2/c.n)*iq;
            v(:,5:end)=K.adcDetect*(2/c.n)*iq(:,5:end);
            a=v(1,:).^2+v(3,:).^2-v(2,:).^2-v(4,:).^2;b=2*(v(1,:).*v(2,:)+v(3,:).*v(4,:));
            energy=sum(v.^2,1);
            assert(all(energy>=c.minEnergy & hypot(a,b)>=c.minLinearity*energy));
            phases(j,:)=atan2(b,a);
        end
        delta=max(abs(phases(:,[1 5])-f(:,[3 4])),[],'all');maxPhase=max(maxPhase,delta);assert(delta<1e-12);
        windows=[5101 6800;1701 6800];
        for event=events.cases(:)'
            if item.beta_deg==event.beta_deg && isequal(p.seed_rows(rep,:),event.seeds(:)')
                windows(end+1,:)=[event.event_frame0(1)+1 event.event_frame0(2)]; %#ok<AGROW>
            end
        end
        counts=zeros(numel(labels),3,size(windows,1));avg=zeros(numel(labels),size(windows,1));
        for k=1:numel(labels)
            % 各路共用基线数字相位生成的频差校正，保持同一时间原点和滑窗。
            diff4=diff(phases(:,k));body=[0;cumsum(-atan2(sin(diff4),cos(diff4))/(4*c.B))];
            angle=split_bias_angle(f(:,4),body,1/1700,c.splitCalibration,p.split_Hz);
            [rates,ready]=timing59_rates(f(:,1),angle,true(p.frames,1),1/1700,s.windows_s(:)');
            [~,d]=timing62_release(rates,ready,archive.D(:)',archive.Z);
            for m=1:size(windows,1)
                idx=windows(m,1):windows(m,2);dir=d(idx,2);
                counts(k,:,m)=[nnz(dir<0) nnz(dir==0) nnz(dir>0)];avg(k,m)=mean(rates(idx,3));
            end
        end
        assert(isequal(squeeze(counts(5,:,1:2))',item.counts));
        rows{end+1}=struct('rep',rep,'beta_deg',item.beta_deg,'truth',item.truth,'peak_V',peak, ...
            'exceeded_ticks',clips,'windows_frame0_exclusive_stop',windows-[1 0], ...
            'counts_neg_wait_pos',counts,'mean_r480_mrad_s',avg); %#ok<AGROW>
        clear codes
    end
    clear stream
    fprintf('Fixed-drive readout: %d conditions checked.\n',numel(rows));
end
assert(numel(rows)==24);
result=struct('labels',{labels},'max_replay_error_rad',maxPhase,'ranges_Vpp',[1 1.6 1], ...
    'input_gains',[1 1 .8],'tested_ticks_per_row',p.frames*c.n,'rows',[rows{:}]);
name=fullfile(folder,'timing68_readout.json');tmp=[tempname(folder) '.json'];
fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);guard=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(result));clear guard
[ok,msg]=movefile(tmp,name,'f');assert(ok,msg);
end
