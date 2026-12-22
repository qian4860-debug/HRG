function cv85d_pilot(g,p)
% 第85D号标量幅值导频补偿子图：仅校正跨阻标量幅值比 |G(T)|，不施加相位旋转！
% 全温相位补偿完全交由 5.44 MHz 闭环一阶数字全通滤波器(AllPassX/Y)实时完成，避免重复补偿。
T=p.Ts*p.frame;
g.input({'Ix','Iy','Qx','Qy','Temp_C'});
g.op('ZeroOrderHold','FrameTemp',{'Temp_C'},'SampleTime',num2str(T,17));
g.sub('Reference_CV',@reference,p);g.link('Reference_CV','FrameTemp');
g.sub('Pilot_Mag',@estimateMag,p);g.link('Pilot_Mag','Reference_CV/1','Reference_CV/2');
for a='xy'
    g.op('Product',['DivI' a],{['I' a],'Pilot_Mag/1'},'Inputs','*/');
    g.op('Product',['DivQ' a],{['Q' a],'Pilot_Mag/1'},'Inputs','*/');
end
g.output({'Ix25','Iy25','Qx25','Qy25','GainRatio','Phase_rad','InRange'},...
    {'DivIx','DivIy','DivQx','DivQy','Pilot_Mag/1','Pilot_Mag/2','Pilot_Mag/3'});
end

function reference(g,p)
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
v=320e-9*a.Rcv;
g.gain('Dc','D',v);g.gain('Sc','Sin',-v);
for k=1:2
    keys={'Dc','Sc'};names={'Real','Imag'};
    key=keys{k};nm=names{k};
    g.prod(['Volts' nm],'Factor',key);
    g.op('Quantizer',['Meter' nm],{['Volts' nm]},'QuantizationInterval',num2str(2^-19,17));
    g.delay(['Last' nm],p.Ts*p.frame);
    g.wire(['Meter' nm],['Last' nm]);
end
g.output({'PilotI_V','PilotQ_V'},{'LastReal','LastImag'});
end

function estimateMag(g,p)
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
g.op('Saturate','SafeGain',{'Gain'},'LowerLimit','0.6','UpperLimit','1.4');
g.op('Trigonometry','Phase',{'QEst','IEst'},'Operator','atan2');
g.output({'SafeRatio','Phase_rad','ValidFlag'},{'SafeGain','Phase','Pass'});
end
