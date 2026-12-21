function cv86_pilot(g,p)
% 第86号前置。独立同温参考通道仅由物理端使用温度，数字端只读取参考载波的两路投影。
% 默认副本匹配共模跨阻温漂。输入为正弦I、余弦Q，输出为恢复至25度名义响应的两轴IQ。
T=p.Ts*p.frame;
g.input({'Ix','Iy','Qx','Qy','Temp_C'});
g.op('ZeroOrderHold','FrameTemp',{'Temp_C'},'SampleTime',num2str(T,17));
g.sub('Reference_CV',@reference,p);g.link('Reference_CV','FrameTemp');
g.sub('Pilot_IQ',@estimate,p);g.link('Pilot_IQ','Reference_CV/1','Reference_CV/2');
for a='xy'
    n=['Axis_' a];g.sub(n,@correct);g.link(n,['I' a],['Q' a],'Pilot_IQ/1','Pilot_IQ/2');
end
g.output({'Ix25','Iy25','Qx25','Qy25','GainRatio','Phase_rad','InRange'},...
    {'Axis_x/1','Axis_y/1','Axis_x/2','Axis_y/2','Pilot_IQ/3','Pilot_IQ/4','Pilot_IQ/5'});
end

function reference(g,p)
% 独立连续校准跨阻，320 nA 正弦输入。帧内准稳态，用离散单极点精确频响计算。
% 投影结果按20位量化，模拟3200点延时累加后的有限读数分辨率。仅此处允许温度输入。
if ~isfield(p,'pilotTrim'),p.pilotTrim=1;end
if ~isfield(p,'pilotLag'),p.pilotLag=0;end
if ~isfield(p,'pilotHold'),p.pilotHold=false;end
a=afeConvPara();w=2*pi*p.f0*p.Ts;
g.input({'T_C'});g.constant('Room',25);
g.sum('Delta','+-','T_C','Room');g.gain('Thermal','Delta',a.tempco);
g.constant('One',1);g.sum('R','++','One','Thermal');
g.constant('Pole_k',-2*pi*a.fcv*p.Ts);
g.op('Product','Exponent',{'Pole_k','R'},'Inputs','*/');
g.op('Math','Pole',{'Exponent'},'Operator','exp');
g.gain('Cos','Pole',cos(w));g.gain('Sin','Pole',sin(w));
g.sum('D','+-','One','Cos');g.sum('B','+-','One','Pole');
g.prod('RealSq','D','D');g.prod('ImagSq','Sin','Sin');g.sum('Norm','++','RealSq','ImagSq');
g.prod('Numerator','R','B');g.op('Product','Factor',{'Numerator','Norm'},'Inputs','*/');
v=320e-9*a.Rcv*p.pilotTrim;
g.gain('Dc','D',v*cos(p.pilotLag));g.gain('Ds','D',v*sin(p.pilotLag));
g.gain('Sc','Sin',v*cos(p.pilotLag));g.gain('Ss','Sin',v*sin(p.pilotLag));
g.sum('Real','+-','Dc','Ss');g.sum('Imag','--','Ds','Sc');
for name={'Real','Imag'}
    key=name{1};n=@(u)[u key];
    g.prod(n('Volts'),'Factor',key);
    g.op('Quantizer',n('Meter'),{n('Volts')},'QuantizationInterval',num2str(2^-19,17));
    g.delay(n('Last'),p.Ts*p.frame);
    g.constant(n('Hold'),double(p.pilotHold));
    g.op('Switch',n('Sample'),{n('Last'),n('Hold'),n('Meter')},'Threshold','0.5');
    g.wire(n('Sample'),n('Last'));
end
g.output({'PilotI_V','PilotQ_V'},{'LastReal','LastImag'});
end

function estimate(g,p)
% 将实测导频除以25度参考复数，幅值越界时保留最近可信系数。首拍使用单位系数。
a=afeConvPara();w=2*pi*p.f0*p.Ts;z=exp(-2*pi*a.fcv*p.Ts);
h=320e-9*a.Rcv*(1-z)/(1-z*exp(-1i*w));
g.input({'I_V','Q_V'});
g.gain('Ic','I_V',real(1/h));g.gain('Is','I_V',imag(1/h));
g.gain('Qc','Q_V',real(1/h));g.gain('Qs','Q_V',imag(1/h));
g.sum('Iraw','+-','Ic','Qs');g.sum('Qraw','++','Is','Qc');
g.prod('II','Iraw','Iraw');g.prod('QQ','Qraw','Qraw');g.sum('Power','++','II','QQ');
g.constant('Low',0.6^2);g.constant('High',1.4^2);
g.op('RelationalOperator','Above',{'Power','Low'},'Operator','>=');
g.op('RelationalOperator','Below',{'Power','High'},'Operator','<=');
g.op('Logic','Valid',{'Above','Below'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','Pass',{'Valid'},'OutDataTypeStr','double');
for key='IQ'
    n=@(u)[key u];
    g.delay(n('Old'),p.Ts*p.frame);
    if key=='I',set_param([g.s '/' n('Old')],'InitialCondition','1');end
    g.sum(n('Delta'),'+-',n('raw'),n('Old'));g.gain(n('Step'),n('Delta'),1/8);
    g.sum(n('Filtered'),'++',n('Old'),n('Step'));
    g.op('Switch',n('Est'),{n('Filtered'),'Pass',n('Old')},'Threshold','0.5');
    g.wire(n('Est'),n('Old'));g.prod(n('Sq'),n('Est'),n('Est'));
end
g.sum('Norm','++','ISq','QSq');
g.op('Sqrt','Gain',{'Norm'});
g.op('Trigonometry','Phase',{'QEst','IEst'},'Operator','atan2');
g.op('Saturate','Safe',{'Norm'},'LowerLimit','0.36','UpperLimit','1.96');
g.op('Product','CoeffI',{'IEst','Safe'},'Inputs','*/');
g.op('Product','CoeffQ',{'QEst','Safe'},'Inputs','*/');
g.output({'Real','Imag','Ratio','Phase_rad','ValidFlag'},{'CoeffI','CoeffQ','Gain','Phase','Pass'});
end

function correct(g)
g.input({'Iin','Qin','Real','Imag'});
g.prod('Ic','Iin','Real');g.prod('Is','Iin','Imag');
g.prod('Qc','Qin','Real');g.prod('Qs','Qin','Imag');
g.sum('I','++','Ic','Qs');g.sum('Q','+-','Qc','Is');
g.output({'Iout','Qout'},{'I','Q'});
end
