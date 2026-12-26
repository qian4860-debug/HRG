function bias91_graph(g,k,gainScale,r2phi)
% 第90号全周周期正交零偏(19项) + 2phi角度纹波直接抑制(4项)原生标量子图，与 bias90.m 逐帧精确等价。
if nargin<4 || isempty(r2phi),r2phi=zeros(4,1);end
if nargin<3 || isempty(gainScale),gainScale=1;end
p=carrier85_params();T=1/1700;
g.input({'Az','S3','Phase','Temp86','UE86','ThermalOK'});
g.op('Saturate','h',{'S3'},'LowerLimit','-1','UpperLimit','1');
g.constant('One',1);g.constant('SplitAxis',2*p.modalAxis);g.constant('DampingAxis',2*p.dampingAxis);
g.sum('Mode','+-','Az','SplitAxis');g.sum('Loss','+-','Az','DampingAxis');
g.gain('Mode2','Mode',2);
trig('C','Mode','cos');trig('S','Mode','sin');trig('D','Loss','sin');
trig('C2','Mode2','cos');trig('S2','Mode2','sin');
trig('SP','Phase','sin');trig('CP','Phase','cos');
g.prod('Projection','h','C');g.op('Gain','Force',{'Projection'},'Gain','pi*v91_splitCal','Multiplication','Element-wise(K.*u)');g.gain('Damp','D',p.dampingHalfDiff);
g.sum('Moment','+-','Force','Damp');g.prod('Square','h','h');g.sum('Linear','+-','One','Square');
g.op('Sqrt','Root',{'Linear'});g.op('Saturate','Floor',{'Root'},'LowerLimit','0.2','UpperLimit','1');
g.gain('TwiceB','Floor',2*p.B);g.op('Product','Mechanical',{'Moment','TwiceB'},'Inputs','*/');

g.constant('T25',25);g.sum('Tdiff','+-','Temp86','T25');g.gain('Tnorm','Tdiff',1/60);
g.op('Saturate','Tclip',{'Tnorm'},'LowerLimit','-1.5','UpperLimit','1.5');
g.constant('Unom',0.7156);g.sum('Udiff','+-','UE86','Unom');g.gain('Unorm','Udiff',1/0.20);
g.op('Saturate','Uclip',{'Unorm'},'LowerLimit','-1.5','UpperLimit','1.5');
g.constant('Zero',0);
g.op('Switch','dT',{'Tclip','ThermalOK','Zero'},'Threshold','0.5');
g.op('Switch','dU',{'Uclip','ThermalOK','Zero'},'Threshold','0.5');

g.gain('V','h',1e-6/.0053);g.constant('U1',1e-6);
g.prod('dT2','dT','dT');g.prod('dTdU','dT','dU');
g.prod('VC','V','C');g.prod('VS','V','S');
g.prod('VC2','V','C2');g.prod('VS2','V','S2');
g.prod('VCP','V','CP');g.prod('VSP','V','SP');
g.prod('VT','V','dT');g.prod('VU','V','dU');
g.prod('VT2','V','dT2');g.prod('VTU','V','dTdU');
g.prod('VCT','VC','dT');g.prod('VST','VS','dT');
g.gain('UT','dT',1e-6);g.gain('UU','dU',1e-6);g.gain('UT2','dT2',1e-6);
g.gain('UC','C',1e-6);g.gain('US','S',1e-6);

terms=strsplit('V VC VS VC2 VS2 VCP VSP VT VU VT2 VTU VCT VST U1 UT UU UT2 UC US');
prev='Mechanical';
for j=1:numel(terms)
    a=['K' num2str(j)];o=['Bias' num2str(j)];
    g.gain(a,terms{j},k(j));g.sum(o,'++',prev,a);prev=o;
end

% 直接 2phi 角度纹波项: 1e-6 * h * ((r1 + r3*dT)*cos(phase) + (r2 + r4*dT)*sin(phase))
g.prod('HCP','h','CP');g.prod('HSP','h','SP');
g.prod('HCP_T','HCP','dT');g.prod('HSP_T','HSP','dT');
g.gain('R1','HCP',r2phi(1)*1e-6);g.gain('R2','HSP',r2phi(2)*1e-6);
g.gain('R3','HCP_T',r2phi(3)*1e-6);g.gain('R4','HSP_T',r2phi(4)*1e-6);
g.sum('Rip','++++','R1','R2','R3','R4');
g.gain('RipScaled','Rip',1/gainScale);

g.delay('OldAz',T);g.wire('Az','OldAz');g.sum('JumpAz','+-','Az','OldAz');
trig('SAz','JumpAz','sin');trig('CAz','JumpAz','cos');
g.op('Trigonometry','WrapAz',{'SAz','CAz'},'Operator','atan2');
g.gain('Bryan','WrapAz',-1/(4*p.B));g.gain('Drift',prev,T);
g.sum('IncRaw','+-','Bryan','Drift');
g.gain('Increment','IncRaw',1/gainScale);
g.delay('AngleZ',T);g.sum('AngleInt','++','AngleZ','Increment');g.wire('AngleInt','AngleZ');
g.sum('AngleOut','+-','AngleInt','RipScaled');
g.output({'angle_rad','bias_rad_s'},{'AngleOut',prev});
    function trig(out,in,op)
        g.op('Trigonometry',out,{in},'Operator',op);
    end
end
