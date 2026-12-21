function s=nav85_inputs(r,project,fit)
% 载波输出转 84C 端口。第0拍为窗尚未完成时的状态，与原生ZOH的首样一致。
% 本试验参考由独立标称振荡器产生，含微小确定性相位扰动。主控制环不读转速/温度/物理状态。
% 共模源按单独的温升标定速率生成，故意保留静态阈值对正常升温过敏的边界。
if nargin<3,fit=[0 0 0 0 1];end
s.az=[0;r.az];s.s3=[0;-r.s3]*fit(5);s.phi2=[0;-r.phi2];k=(0:numel(r.az))';t=k/1700;
s.rawAng=-unwrap(s.az)/(4*.277)-fit(1)*t-fit(2)*t.^2-fit(3)*cos(s.phi2)-fit(4)*sin(s.phi2);
s.refStrobe=double(k>=637 & mod(k-212,425)==0);
s.refSeq=cumsum(s.refStrobe);s.refT0=k-425;s.refT1=k;
s.refValidIn=ones(size(t));s.sourceStatus=s.refValidIn;
s.fRef=50+.002*sin(2*pi*1.2*t);
s.common_mHz=200-8.5*((k-212.5)/1700);s.commonValid=s.refValidIn;s.commonT1=k;
s.cmCount=k;s.cmChallenge=.08*(2*mod(s.refSeq,2)-1);
s.cmResponse=.001*round((s.common_mHz+s.cmChallenge)*1000);
s.cal=jsondecode(fileread(fullfile(project,'research','prl_serial_soc_20261208','timing76_fit.json')));
v=jsondecode(fileread(fullfile(project,'research','matched_direction_windows_20261130','timing62_calibration.json')));
s.cal.zThr=v.D(2);s.cal.dThr=v.Z(2,1);
end
