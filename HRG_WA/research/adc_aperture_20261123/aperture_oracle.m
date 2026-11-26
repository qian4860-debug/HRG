function aperture_oracle(root,folder)
% 用原始逐拍参考直接算非零孔径错位的实数码/积分角，给快模提供独立对照。
arguments
    root (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
old=fullfile(root,'research','three_angle_observation_20261115'); addpath(old);
ref=jsondecode(fileread(fullfile(old,'split_bias_verification.json')));
W=ref.modes(strcmp({ref.modes.mode},'tdm_shared')).calibration_rad_s;
defs=[12 28.125 -.3 0 4;16 61.875 .3 4 0]; rows={};
for s=defs'
    [c,delta]=aperture_config(root,s(1),s(2),s(3),s(4:5)');
    [~,trace,~,mon,obs]=five_reference(c,true);
    valid=obs(:,5:8)==1; assert(all(valid,'all') && all(trace(:,22)==0) && all(mon(:,9)==0));
    t=obs(:,1)-obs(1,1); comp=split_bias_angle(obs(:,4),obs(:,9),c.frame*c.Ts,W,.05);
    err=zeros(1,2); windows=[.02 .06;.16 .24];
    for w=1:2
        sel=t>=windows(w,1)&t<windows(w,2); x=t(sel)-mean(t(sel));
        err(w)=1000*(x'*comp(sel))/(x'*x)-s(3);
    end
    z=mon(logical(mon(:,2)),7:8)/c.adcStep;
    % 记录每帧四倍角、发布角和逐轴码和、码平方和，供独立快模端到端交叉检查。
    rows{end+1}=struct('bits',s(1),'beta_deg',s(2),'speed_mrad_s',s(3),'offset_eighths',s(4:5)',...
        'composition_error',delta,'frame_times_s',t,'azimuth4_rad',obs(:,4),'body_rad',obs(:,9),...
        'corrected_error_mrad_s',err,'valid_codes_sum',sum(z),'valid_codes_sum_sq',sum(z.^2),...
        'valid_samples',size(z,1),'adc_peak_V',max(abs(mon(:,5:6)),[],'all'));
end
fid=fopen(fullfile(folder,'aperture_oracle.json'),'w','n','UTF-8'); assert(fid>=0);
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode([rows{:}]));
end
