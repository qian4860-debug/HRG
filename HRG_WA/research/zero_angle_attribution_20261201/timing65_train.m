function timing65_train(project,folder)
% 专用零输入、无随机扰动校准。用于方向支路的静止残余表在弱速留出试验之前冻结。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(folder,'timing65_protocol.json')));angles=s.angles_deg(:);n=numel(angles);
phase=zeros(s.frames,n);residual=zeros(n,1);rows=cell(n,1);dt=1/s.frame_rate_Hz;
late=(1:s.frames)'>s.epoch_starts_frame0(end);
for i=1:n
    [c,K]=timing65_setup(project,s,angles(i),.05,0,s.paired_seeds(1,:));
    c.p.adc_noise_rms=0;c.p.adc_dither_lsb_rms=0;
    [f,st]=adc55_fast_run(c,K,[],false);good=all(f(:,[7 8 10])==1,2);
    assert(all(good) && ~st.adc_clip_ticks && ~st.dac_clip_ticks);
    corrected=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
    rate=timing59_rates(f(:,1),corrected,good,dt,s.windows_s(:)');
    residual(i)=mean(rate(late,3));phase(:,i)=f(:,4);
    rows{i}=struct('beta_deg',angles(i),'az4',f(:,4),'raw_rad',f(:,9));
end
ref=angle(mean(exp(1i*phase(late,ceil(n/2)))));
coord=atan2(sin(phase(late,:)-ref),cos(phase(late,:)-ref));mid=mean(coord,1);
[knots,order]=sort(mid);assert(all(diff(knots)>.02) && max(abs(coord),[],'all')<pi-.05);
value=struct('revision',s.revision,'ref_rad',ref,'knots_rad',knots,'residual_mrad_s',residual(order)', ...
    'beta_order_deg',angles(order)','split_weights',c.splitCalibration,'t',f(:,1),'rows',[rows{:}]);
fid=fopen(fullfile(folder,'timing65_training.json'),'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(value)); %#ok<NASGU>
fprintf('7 clean calibration runs, residual range [%.8g, %.8g] mrad/s.\n',min(residual),max(residual));
end
