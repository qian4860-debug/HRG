function bridge85(g)
% 1700 Hz 接口。相位正号转到第84号的约定，角增量跨 ±π 解缠。独立测试激励只接观察器。
% 如果使用实际传感器，应以实测主报文和辅助通道替换 Oscillators 子图。
T=1/1700;g.input({'angle4','s3','phase2'});
g.op('Gain','S3_sign',{'s3'},'Gain','-bias85_5','Multiplication','Element-wise(K.*u)');g.gain('Phase_sign','phase2',-1);
g.sub('Oscillators',@testClock,T);
g.delay('OldAz',T);g.wire('angle4','OldAz');g.sum('Delta','+-','angle4','OldAz');
g.op('Trigonometry','sinD',{'Delta'},'Operator','sin');g.op('Trigonometry','cosD',{'Delta'},'Operator','cos');
g.op('Trigonometry','Wrapped',{'sinD','cosD'},'Operator','atan2');
g.gain('Bryan','Wrapped',-1/(4*.277));g.delay('Previous',T);
g.sum('Integral','++','Previous','Bryan');g.wire('Integral','Previous');
g.gain('Seconds','Oscillators/1',T);g.prod('Square','Seconds','Seconds');
g.op('Trigonometry','cosP',{'Phase_sign'},'Operator','cos');g.op('Trigonometry','sinP',{'Phase_sign'},'Operator','sin');
keys={'Seconds','Square','cosP','sinP'};
for j=1:4
    g.op('Gain',['B' num2str(j)],keys(j),'Gain',['bias85_' num2str(j)],'Multiplication','Element-wise(K.*u)');
end
g.sum('Corrected','+----','Integral','B1','B2','B3','B4');
g.output({'az_rad','stokes','phi_rad','df_mHz','valid','raw_rad','strobe','seq','t0','t1','status',...
    'cm_mHz','cm_valid','cm_t1','count','check_mHz','response_mHz'},...
    {'angle4','S3_sign','Phase_sign','Oscillators/2','Oscillators/3','Corrected',...
    'Oscillators/4','Oscillators/5','Oscillators/6','Oscillators/1','Oscillators/3','Oscillators/7',...
    'Oscillators/3','Oscillators/1','Oscillators/8','Oscillators/9','Oscillators/10'});
end

function testClock(g,T)
% 零基端点，425帧一包，零通信延时。独立共模通道按温升产生 −8.5 mHz/s 的线性漂移。
% 这里给出合成的计数与自检应答，无法代表真实传感器独立性。
g.block('Constant','One','Value','1','SampleTime',num2str(T,17));
for name={'Tick','AuxTick'}
    n=name{1};g.delay(n,T);g.sum(['Inc' n],'++',n,'One');g.wire(['Inc' n],n);
end
g.constant('N',425);g.constant('Offset',212);g.sum('Left','+-','Tick','N');
g.sum('Grid','+-','Tick','Offset');g.op('Math','Remainder',{'Grid','N'},'Operator','mod');
g.constant('First',637);g.constant('Zero',0);
g.op('RelationalOperator','Complete',{'Tick','First'},'Operator','>=');
g.op('RelationalOperator','Aligned',{'Remainder','Zero'},'Operator','==');
g.op('Logic','Header',{'Complete','Aligned'},'Operator','AND','Inputs','2');
g.op('DataTypeConversion','Packet',{'Header'},'OutDataTypeStr','double');
g.delay('OldSeq',T);g.sum('Index','++','Packet','OldSeq');g.wire('Index','OldSeq');
g.gain('Phase','Tick',2*pi*1.2*T);
g.op('Trigonometry','Drift',{'Phase'},'Operator','sin');g.gain('Jitter','Drift',.002);
g.constant('Nominal',50);g.sum('Reference','++','Nominal','Jitter');
g.constant('Center',212.5);g.sum('MidTime','+-','AuxTick','Center');
g.gain('Slope','MidTime',-8.5*T);g.constant('Offset_mHz',200);g.sum('Common','++','Offset_mHz','Slope');
g.constant('Two',2);g.op('Math','Flip',{'Index','Two'},'Operator','mod');
g.gain('High','Flip',.16);g.constant('Half',.08);g.sum('Pilot','+-','High','Half');
g.sum('WithPilot','++','Common','Pilot');g.gain('LSB','WithPilot',1000);
g.op('Rounding','Code',{'LSB'},'Operator','round');g.gain('Response','Code',.001);
g.output({'tick','frequency','valid','packet','index','left','common','count','pilot','response'},...
    {'Tick','Reference','One','Packet','Index','Left','Common','AuxTick','Pilot','Response'});
end
