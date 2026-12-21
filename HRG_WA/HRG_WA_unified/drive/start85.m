function start85(g,p,mode)
% 每帧一次。I为同相正弦检波、Q为余弦检波。控制跟踪能量和正交，方位自由。
% 由测得的双相角差进行一阶滤波与群时延外推。首次能量不足时双轴注入，不读表头角度。
g.input({'Ix','Iy','Qx','Qy'});
x={'Ix','Iy','Qx','Qy'};opp={'Qy','Qx','Iy','Ix'};
for k=1:4,g.prod(['Square' x{k}],x{k},x{k});end
s={'SquareIx','SquareIy','SquareQx','SquareQy'};
g.sum('Energy','++++',s{:});g.sum('Real','++--',s{:});g.sum('R','+-+-',s{:});
for k=1:2
    g.prod(['Cross' num2str(k)],x{k},opp{k});
    g.prod(['Dot' num2str(k)],x{k},x{k+2});
end
g.prod('Xprod','Ix','Iy');g.prod('Yprod','Qx','Qy');
g.sum('Tensor','++','Xprod','Yprod');g.gain('S','Tensor',2);
g.op('Trigonometry','Azimuth',{'S','R'},'Operator','atan2');
g.sum('ImagHalf','++','Dot1','Dot2');g.gain('Imag','ImagHalf',2);
g.op('Trigonometry','Phi2',{'Imag','Real'},'Operator','atan2');
g.sum('Det','+-','Cross1','Cross2');g.gain('Orth','Det',2);
g.op('Sqrt','Amplitude',{'Energy'});g.constant('One',1);
g.sum('Error','+-','One','Amplitude');g.gain('AGC','Error',p.agc);
g.constant('Loss',pi*p.f0/p.Q);g.sum('Restore','++','Loss','AGC');
g.op('Saturate','Cap',{'Restore'},'LowerLimit',num2str(-p.capture),'UpperLimit',num2str(p.capture));
g.op('Saturate','Den',{'Amplitude'},'LowerLimit','0.001','UpperLimit','inf');
g.op('Product','Radial',{'Cap','Den'},'Inputs','*/');
g.prod('Den2','Den','Den');g.op('Product','Norm',{'Orth','Den2'},'Inputs','*/');
g.gain('Quench','Norm',p.quad);
sg={'-','+','+','-'};
for j=1:4
    g.prod(['E' x{j}],'Radial',x{j});g.prod(['B' x{j}],'Quench',opp{j});
    g.sum(['F' x{j}],['+' sg{j}],['E' x{j}],['B' x{j}]);
end
T=p.frame*p.Ts;
g.delay('Previous',T);g.wire('Phi2','Previous');g.sum('Step','+-','Phi2','Previous');
g.op('Trigonometry','StepSin',{'Step'},'Operator','sin');
g.op('Trigonometry','StepCos',{'Step'},'Operator','cos');
g.op('Trigonometry','Wrap',{'StepSin','StepCos'},'Operator','atan2');
g.delay('Memory',T);g.sum('Innovation','+-','Wrap','Memory');g.gain('LP','Innovation',1/64);
g.sum('Filtered','++','Memory','LP');g.wire('Filtered','Memory');
g.op('Gain','Advance',{'Filtered'},'Gain','prlLead','Multiplication','Element-wise(K.*u)');
g.op('Trigonometry','cosA',{'Advance'},'Operator','cos');g.op('Trigonometry','sinA',{'Advance'},'Operator','sin');
gain=-2*2*pi*p.f0*p.q0/(p.b*p.driveGain*(1-.75*(mode~=1))*(1+(mode==3)));
seed=[p.seedX p.seedY 0 0];
for k=1:4
    n=@(t)[t x{k}];q=mod(k+1,4)+1;
    g.prod(n('Direct'),['F' x{k}],'cosA');g.prod(n('Shift'),['F' x{q}],'sinA');
    if k<=2,signs='+-';else,signs='++';end
    g.sum(n('Rot'),signs,n('Direct'),n('Shift'));
    g.constant(n('Kick'),seed(k));
    g.op('Switch',n('Mode'),{n('Rot'),'Amplitude',n('Kick')},'Threshold','.0005');
    g.gain(n('Drive'),n('Mode'),gain);
end
g.output({'cmdIx','cmdIy','cmdQx','cmdQy','E','S3','angle4','phase2','lead_rad'},...
    {'DriveIx','DriveIy','DriveQx','DriveQy','Energy','Norm','Azimuth','Phi2','Advance'});
end
