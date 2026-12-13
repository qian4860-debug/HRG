function s=a4_tick_scalar(s,x,y,clipX,clipY,p,c)
% 数字闭环每拍状态机：先输出旧状态对应的u/d，再消费本拍ADC。
% x、y 分别为 X/Y 电压（V），clipX、clipY 为各自的截幅标识。
% 相位为rad，freq字段实际为角频率rad/s，IQ为解嵌后的运动电荷C。
% Fc/Fs为电荷加速度的余弦/正弦系数；复数约定F=Fc-j*Fs。
% 40点窗口完整后才更新IQ与控制；center为输入采样时刻均值。
% available=end+Ts；本拍完成的新结果到下一拍Outputs才发布。
% 算法不读取真值；heading预测只使用相邻有效测量。
% D0 仍由旧状态确定，本入口仅写下一拍状态，独立的输出和诊断由外层 S 函数读取。
if isempty(s),s=sn_state('unpack',sn_state('init',p));end
t=s.k*p.Ts;
[~,dacclip]=a4_drive(s,p,c);
s.sat=s.sat+any(dacclip);s.window_dac_clip=s.window_dac_clip||any(dacclip);
% 【中文步骤】第二阶段：完整窗口到达，统一更新解调、有效性与慢速控制。
if s.count==0,s.start=t;s.sumt=0;s.finite_window=1;s.window_clip=0;end
finite=isfinite(x)&&isfinite(y);s.finite_window=s.finite_window&&finite;
s.window_clip=s.window_clip||clipX~=0||clipY~=0;
if ~finite,x=0;y=0;end
% 【中文步骤】同步混频：乘cos和sin并累加；系数2补偿正弦平均的1/2。
s.sumI(1)=s.sumI(1)+2*x*cos(s.phase);s.sumQ(1)=s.sumQ(1)+2*x*sin(s.phase);
s.sumI(2)=s.sumI(2)+2*y*cos(s.phase);s.sumQ(2)=s.sumQ(2)+2*y*sin(s.phase);
s.sumt=s.sumt+t;s.count=s.count+1;
% 【中文步骤】第二阶段：完整窗口到达，统一更新解调、有效性与慢速控制。
if s.count==round(p.Tc/p.Ts)
% 【中文步骤】z=I-jQ的复相量约定；通过检测矩阵解嵌得到运动电荷。
 z=(s.sumI-1i*s.sumQ)/s.count;
 if p.calibrate_detection,z=c.detect\z;condition=cond(c.detect);else,z=z/c.nominal_detect;condition=1;end
 old=pcn_validity(s.I,s.Q,p,~s.valid,condition);oldcenter=s.center;oldcp=s.cp;
 [s,z]=sn_smooth(s,z,p,condition,s.window_clip||s.window_dac_clip||~s.finite_window);
 s.I=real(z);s.Q=-imag(z);q=pcn_validity(s.I,s.Q,p,s.window_clip||s.window_dac_clip||~s.finite_window||~s.raw_valid,condition);
% 【中文步骤】三个时间不能混用：采样末点、窗口中心、下一拍可用时间。
 s.frame_start=s.start;s.frame_end=t;s.center=s.sumt/s.count;s.available=t+p.Ts;
 s.energy=q.energy;s.linearity=q.linearity;s.valid=q.valid;s.id=s.id+1;s.frame_clip=s.window_clip;s.frame_dac_clip=s.window_dac_clip;
 if q.valid
  s.heading_rate=0;
  if old.valid&&s.center>oldcenter
   delta=2*(q.pattern_angle-old.pattern_angle);
   s.heading_rate=atan2(sin(2*delta),cos(2*delta))/2/(s.center-oldcenter);
   s.heading_rate=max(-p.max_heading_rate,min(p.max_heading_rate,s.heading_rate));
  end
% 【中文步骤】建幅PI：用目标电荷减当前幅值，加入本征损耗前馈。
  aa=sqrt(q.energy);e=s.I/max(norm(s.I),p.charge_target*1e-6);err=p.charge_target-aa;
  w=2*pi*p.f0;wn=2*pi*p.agc_bw;kp=2*w*(1.6*wn-p.gamma_intrinsic);ki=2*w*wn^2;
  ff=2*w*p.gamma_intrinsic*p.charge_target;rawf=ff+kp*err+ki*s.integ;
  lim=.6*p.b*p.vmax;
% 【中文步骤】条件积分抗饱和：饱和时仅允许能把控制量拉回范围的积分方向。
  if abs(rawf)<lim||sign(err)~=sign(rawf),s.integ=s.integ+p.Tc*err;end
  fr=max(-lim,min(lim,ff+kp*err+ki*s.integ));
  % Starting a virtual rotation during amplitude acquisition makes commanded
  % Cp differ from achieved Cp because the amplitude estimate is delayed.
  % Gate at a declared settling condition; retain this actual command history.
% 【中文步骤】虚拟进动门控：建幅阶段不施加；保留实际命令供导航扣除。
  s.cp=0;
  if s.center>=p.virtual_start_min_s && abs(aa/p.charge_target-1)<p.virtual_settle_fraction,s.cp=p.virtual_rate;end
  s.heading_rate=s.heading_rate+s.cp-oldcp;
% 【中文步骤】正弦力分量补能并施加切向虚拟进动；余弦分量抑制横向正交。
  s.Fs=-fr*e-2*w*aa*s.cp*[-e(2);e(1)];
  s.Fc=-2*w*2*pi*p.quad_bw*(s.Q-e*(e'*s.Q));
% 【中文步骤】归一化相位检测器驱动角频率修正，并限制最大失谐。
  detector=s.I'*s.Q/max(q.energy,p.charge_target^2*1e-4);
  s.freq=w+max(-p.max_detune,min(p.max_detune,-p.pll_gain*detector));
% 【中文步骤】无效帧时冻结积分、撤去控制力，避免把不可观角当真值继续闭环。
 else
  % Freeze integrator and disable force after a genuinely invalid full frame.
  s.Fc(:)=0;s.Fs(:)=0;s.cp=0;s.heading_rate=0;
 end
 s.count=0;s.sumI(:)=0;s.sumQ(:)=0;s.window_dac_clip=0;
end
% 【中文步骤】最后推进本振和拍号；即使窗口未完成也逐拍推进。
s.phase=mod(s.phase+s.freq*p.Ts,2*pi);s.k=s.k+1;
end
