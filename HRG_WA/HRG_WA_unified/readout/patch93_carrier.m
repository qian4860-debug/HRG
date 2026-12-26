function patch93_carrier(s,p)
% Use only the antisymmetric component of the fractional pole change.
T=num2str(p.Ts*p.frame,17);fast=num2str(p.Ts,17);g=plant83Graph(s);
a=plant83Graph([s '/ThermalEQ']);
iq={'probeIA','probeQA','probeIB','probeQB'};
for k=1:4
    g.block('Inport',iq{k},'Port',num2str(k),'PortDimensions','1','SampleTime',T,'Interpolate','off');
    a.block('Inport',iq{k},'Port',num2str(k+2),'PortDimensions','1');
    g.wire(iq{k},'ThermalEQ',k+2);
end
a.sub('DualProbe',@track93_phase_graph,p);
a.link('DualProbe',iq{:},'temp86','thermalOK');
a.block('Constant','Enabled','Value','track93');
for j=1:2
    id=char(64+j);tag=['Fc' id];src=['DualProbe/' num2str(j)];
    a.op('Product',['Ratio' id],{src,tag},'Inputs','*/');
end
a.sum('Difference','+-','RatioA','RatioB');a.gain('Half','Difference',.5);
a.prod('Offset','Enabled','Half');
for j=1:2
    id=char(64+j);tag=['Fc' id];
    delete_line(a.s,[tag '/1'],['Exp' id '/1']);
    op='++';if j==2,op='+-';end
    a.sum(['Scale' id],op,'One','Offset');
    a.prod(['Tracked' id],tag,['Scale' id]);a.wire(['Tracked' id],['Exp' id]);
end
for j=1:4
    key={'fitA','fitB','phaseDelta','pairOK'};name=key{j};
    a.block('Outport',name,'Port',num2str(6+j),'PortDimensions','1');
    a.wire(['DualProbe/' num2str(j)],name);
    g.block('Outport',name,'Port',num2str(30+j),'PortDimensions','1');
    g.wire(['ThermalEQ/' num2str(6+j)],name);
end
a.finish();g.sizeports('ThermalEQ');
% Excitation is confined to the analog transducers and true mechanical rate.
for id='AB'
    h=plant83Graph([s '/Acquisition/Piezo_CV_AFE' id]);
    delete_line(h.s,'Exponent/1','Argument/1');
    h.block('Step','Change','Time','0.65','Before','0','After','step93','SampleTime',fast);
    h.block('Step','Reverse','Time','1.7','Before','0','After','flip93','SampleTime',fast);
    op='+++';if id=='B',op='+--';end
    h.sum('Shift',op,'One','Change','Reverse');
    h.prod('Injected','Exponent','Shift');h.wire('Injected','Argument');h.finish();
end
for id='xy'
    d=plant83Graph([s '/Drive/DAC' id]);
    delete_line(d.s,'Carry/1','Request/2');
    d.block('Constant','EnableEF','Value','ef93');d.prod('Applied','Carry','EnableEF');
    d.wire('Applied','Request',2);d.finish();
end
h=plant83Graph([s '/Condition']);
delete_line(h.s,'Rate/1','rad_s/1');
at=[2.2 3.8 5.4 7];delta=[-20 10 -10 20];labels=cell(1,4);
for k=1:4
    labels{k}=['Event' num2str(k)];
    h.block('Step',labels{k},'Time',num2str(at(k)),'Before','0',...
        'After',[num2str(delta(k)) 'e-6*motion93'],'SampleTime',fast);
end
h.sum('AngularRate','+++++','Rate',labels{:});h.wire('AngularRate','rad_s');h.finish();
g.finish();
end
