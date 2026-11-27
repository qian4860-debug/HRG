function report=timing56_frame_residual(project,folder)
% 机理对照：固定同步零速闭环的驱动与各帧初态，旁路观察 Y 通道延时后的干净电压。
% 已知真值只用于计算理想旋转残差，此诊断不产生控制命令、不标定任何待测轨迹。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
addpath(fullfile(project,'research','adc_robustness_20261123'), ...
    fullfile(project,'research','adc_aperture_20261123'));
rows={};
for beta=[28.125 61.875]
    c=aperture_config(project,16,beta,0,[0 0]); K=adc55_frame_kernel(c);
    [obs,stats,codes]=adc55_fast_run(c,K,[],true);
    assert(all(obs(:,8)==1) && stats.adc_clip_ticks==0 && stats.dac_clip_ticks==0);
    % 仅保存同一感测窗始态。两条观测支路共用这组数据，包括每拍实际 DAC 码。
    states=zeros(c.stateCount,size(obs,1)); x=c.x0;
    for j=1:size(obs,1)
        u=codes.dac((j-1)*c.n+(1:c.n),:)*c.dacStep;
        states(:,j)=K.base*x+K.input*reshape(u',[],1);
        x=K.advance*states(:,j);
    end
    first=c.validStart-c.senseStart; channel=2*(first+(1:c.n));
    nominal=K.cv(channel,:)*states; H=K.sense;
    nominalIQ=(2/c.n)*(H'*nominal); t=obs(:,1)-obs(1,1);
    nominalResid=nominal-H*nominalIQ;
    for offset=[1 4]
        d=aperture_config(project,16,beta,0,[0 offset]);
        shiftedKernel=adc55_frame_kernel(d);
        shifted=shiftedKernel.cv(channel,:)*states;
        iq=(2/c.n)*(H'*shifted);
        phase=offset*c.Ts*c.w/8; rot=[cos(phase) -sin(phase);sin(phase) cos(phase)];
        % 对同样幅值的纯载波，延时导致系数乘 rot'，理想相位校正应逐帧还原。
        pureShift=H*(rot'*nominalIQ);
        pureDelta=rot*((2/c.n)*(H'*pureShift))-nominalIQ;
        assert(max(abs(pureDelta),[],'all')<1e-12);
        for w=1:2
            windows=[.02 .06;.16 .24]; mask=t>=windows(w,1)&t<windows(w,2);
            raw=iq(:,mask)-nominalIQ(:,mask);
            corrected=rot*iq(:,mask)-nominalIQ(:,mask);
            rmsIQ=@(v)sqrt(mean(sum(v.^2,1)));
            rows{end+1}=struct('bits',16,'beta_deg',beta,'delay_ns',offset*c.Ts*1e9/8, ...
                'window_s',windows(w,:),'frames',nnz(mask),'raw_iq_rms_V',rmsIQ(raw), ...
                'corrected_iq_rms_V',rmsIQ(corrected), ...
                'waveform_noncarrier_rms_V',sqrt(mean(nominalResid(:,mask).^2,'all')), ...
                'pure_sine_iq_residual_max_V',max(abs(pureDelta(:,mask)),[],'all')); %#ok<AGROW>
        end
    end
end
report=struct('scope','same nominal states; open diagnostic; unquantized Y channel; oracle phase', ...
    'rows',[rows{:}]);
fid=fopen(fullfile(folder,'timing56_frame_residual.json'),'w','n','UTF-8'); assert(fid>=0);
cl=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end
