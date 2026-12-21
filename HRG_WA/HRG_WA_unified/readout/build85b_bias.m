function build85b_bias(g,k)
% 以标量原生算子实现 bias85b。驻波角和正交分量均取载波侧符号。
p=carrier85_params();T=1/1700;
g.input({'Az','S3','Phase','GainCV'});
g.op('Saturate','h',{'S3'},'LowerLimit','-1','UpperLimit','1');
g.constant('One',1);g.constant('SplitAxis',2*p.modalAxis);g.constant('DampingAxis',2*p.dampingAxis);
g.sum('Mode','+-','Az','SplitAxis');g.sum('Loss','+-','Az','DampingAxis');
trig('C','Mode','cos');trig('D','Loss','sin');trig('SP','Phase','sin');trig('CP','Phase','cos');
g.prod('Projection','h','C');g.gain('Force','Projection',pi*p.splitHz);g.gain('Damp','D',p.dampingHalfDiff);
g.sum('Moment','+-','Force','Damp');g.prod('Square','h','h');g.sum('Linear','+-','One','Square');
g.op('Sqrt','Root',{'Linear'});g.op('Saturate','Floor',{'Root'},'LowerLimit','0.2','UpperLimit','1');
g.gain('TwiceB','Floor',2*p.B);g.op('Product','Mechanical',{'Moment','TwiceB'},'Inputs','*/');
g.gain('V','h',1e-6/.0053);g.constant('Center',.85);g.sum('X','+-','C','Center');
g.sum('Offset','+-','GainCV','One');g.gain('Units','Offset',1250);bound('Temp','Units');
for n={'Az','Phase'}
    v=n{1};g.delay(['Old' v],T);g.wire(v,['Old' v]);g.sum(['Jump' v],'+-',v,['Old' v]);
    trig(['S' v],['Jump' v],'sin');trig(['C' v],['Jump' v],'cos');
    g.op('Trigonometry',['Wrap' v],{['S' v],['C' v]},'Operator','atan2');
end
g.delay('Memory',T);g.gain('Prior','Memory',63/64);g.gain('Now','WrapPhase',1/64);
g.sum('Mean','++','Prior','Now');g.wire('Mean','Memory');g.gain('Milli','Mean',1000);
g.constant('Nominal',1.32);g.sum('Change','+-','Milli','Nominal');bound('W','Change');
g.prod('VS','V','SP');g.prod('VC','V','CP');g.prod('VT','V','Temp');g.prod('VW','V','W');g.prod('VX','V','X');
g.prod('VST','VS','Temp');g.prod('VCT','VC','Temp');g.prod('VSX','VS','X');g.prod('VCX','VC','X');
g.prod('VXX','VX','X');g.prod('VWX','VW','X');
terms=strsplit('V VS VC VT VW VX VST VCT VSX VCX VXX VWX');prev='Mechanical';
for j=1:numel(terms)
    a=['K' num2str(j)];o=['Bias' num2str(j)];
    g.gain(a,terms{j},k(j));g.sum(o,'++',prev,a);prev=o;
end
g.gain('Bryan','WrapAz',-1/(4*p.B));g.gain('Drift',prev,T);g.sum('Increment','+-','Bryan','Drift');
g.delay('AngleZ',T);g.sum('Angle','++','AngleZ','Increment');g.wire('Angle','AngleZ');
g.output({'angle_rad','bias_rad_s'},{'Angle',prev});
    function trig(out,in,op)
        g.op('Trigonometry',out,{in},'Operator',op);
    end
    function bound(out,in)
        g.op('Saturate',out,{in},'LowerLimit','-5','UpperLimit','5');
    end
end
