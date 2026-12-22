function build85d_bias(g,k,gainScale)
% 第85D号全温全Q物理状态零偏与标度补偿原生标量子图，与 bias85d.m 逐帧精确一致。
if nargin<3,gainScale=1;end
p=carrier85_params();T=1/1700;
g.input({'Az','S3','Phase','Temp86','UE86','ThermalOK'});
g.op('Saturate','h',{'S3'},'LowerLimit','-1','UpperLimit','1');
g.constant('One',1);g.constant('SplitAxis',2*p.modalAxis);g.constant('DampingAxis',2*p.dampingAxis);
g.sum('Mode','+-','Az','SplitAxis');g.sum('Loss','+-','Az','DampingAxis');
trig('C','Mode','cos');trig('D','Loss','sin');trig('SP','Phase','sin');trig('CP','Phase','cos');
g.prod('Projection','h','C');g.gain('Force','Projection',pi*p.splitHz);g.gain('Damp','D',p.dampingHalfDiff);
g.sum('Moment','+-','Force','Damp');g.prod('Square','h','h');g.sum('Linear','+-','One','Square');
g.op('Sqrt','Root',{'Linear'});g.op('Saturate','Floor',{'Root'},'LowerLimit','0.2','UpperLimit','1');
g.gain('TwiceB','Floor',2*p.B);g.op('Product','Mechanical',{'Moment','TwiceB'},'Inputs','*/');

% 归一化在线温度与损耗偏离（ThermalOK<0.5 时保持 0）
g.constant('T25',25);g.sum('Tdiff','+-','Temp86','T25');g.gain('Tnorm','Tdiff',1/60);
g.op('Saturate','Tclip',{'Tnorm'},'LowerLimit','-1.5','UpperLimit','1.5');
g.constant('Unom',0.7156);g.sum('Udiff','+-','UE86','Unom');g.gain('Unorm','Udiff',1/0.20);
g.op('Saturate','Uclip',{'Unorm'},'LowerLimit','-1.5','UpperLimit','1.5');
g.constant('Zero',0);
g.op('Switch','dT',{'Tclip','ThermalOK','Zero'},'Threshold','0.5');
g.op('Switch','dU',{'Uclip','ThermalOK','Zero'},'Threshold','0.5');

g.gain('V','h',1e-6/.0053);g.constant('Center',.85);g.sum('X','+-','C','Center');
g.prod('dT2','dT','dT');g.prod('dTdU','dT','dU');
g.prod('VS','V','SP');g.prod('VC','V','CP');g.prod('VT','V','dT');g.prod('VU','V','dU');g.prod('VX','V','X');
g.prod('VT2','V','dT2');g.prod('VTU','V','dTdU');g.prod('VST','VS','dT');g.prod('VCT','VC','dT');
g.prod('VXT','VX','dT');g.prod('VXX','VX','X');
g.gain('UT','dT',1e-6);g.gain('UU','dU',1e-6);g.gain('UT2','dT2',1e-6);

terms=strsplit('V VS VC VT VU VX VT2 VTU VST VCT VXT VXX UT UU UT2');
prev='Mechanical';
for j=1:numel(terms)
    a=['K' num2str(j)];o=['Bias' num2str(j)];
    g.gain(a,terms{j},k(j));g.sum(o,'++',prev,a);prev=o;
end
g.delay('OldAz',T);g.wire('Az','OldAz');g.sum('JumpAz','+-','Az','OldAz');
trig('SAz','JumpAz','sin');trig('CAz','JumpAz','cos');
g.op('Trigonometry','WrapAz',{'SAz','CAz'},'Operator','atan2');
g.gain('Bryan','WrapAz',-1/(4*p.B));g.gain('Drift',prev,T);
g.sum('IncRaw','+-','Bryan','Drift');
g.gain('Increment','IncRaw',1/gainScale);
g.delay('AngleZ',T);g.sum('Angle','++','AngleZ','Increment');g.wire('Angle','AngleZ');
g.output({'angle_rad','bias_rad_s'},{'Angle',prev});
    function trig(out,in,op)
        g.op('Trigonometry',out,{in},'Operator',op);
    end
end
