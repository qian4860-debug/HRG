function afe83_core(s,kind,p)
% 压电整机共用模块。按单通道建模，每个数字寄存器的初值均为零。
% 电压、注入误差均按 V，跨阻输入按 A。将常数固定进块参数，打开 SLX 不执行脚本。
T=str(p.Ts); auto=true;
switch kind
case 'Piezo_CV_AFE'
    % 正极性跨阻。等效伪电阻 R(T) 影响极点和增益，采样后按精确单极点更新。
    rho=1+p.tempco*(p.temperature-25); assert(rho>0);
    a=exp(-2*pi*p.fcv*p.Ts/rho);
    inp('current_A',1);inp('noise_V',2);
    zoh('Sample','current_A'); zoh('VoltageNoise','noise_V');
    gain('Transimpedance','Sample',p.Rcv*rho*(1-a));
    plus('CV','++');delay('Memory','CV');gain('Pole','Memory',a);
    wire('Transimpedance','CV',1);wire('Pole','CV',2);
    gain('ChannelTrim','CV',p.gainTrim);
    sum2('AddNoise','ChannelTrim','VoltageNoise','++');
    sat('Rails','AddNoise',-p.rail,p.rail);
    out('readout_V',1,'Rails');
case 'TDM_Switch_Bleed'
    % 帧相位由外部主时钟决定，0..799驱动、800..1199泄放、1200..2799读出、余下隔离。
    inp('tick',1);constant('Length',p.frame);
    op('Math Operations/Math Function','Phase','Operator','mod');
    wire('tick','Phase',1);wire('Length','Phase',2);
    threshold('DriveOnly','Phase','<',p.driveEnd);
    threshold('BeforeSense','Phase','<',p.bleedEnd);
    threshold('BeforeGuard','Phase','<',p.readEnd);
    sum2('Discharge','BeforeSense','DriveOnly','+-');
    sum2('Read','BeforeGuard','BeforeSense','+-');
    constant('One',1);sum2('Float','One','BeforeGuard','+-');
    out('drive',1,'DriveOnly');out('bleed',2,'Discharge');out('sense',3,'Read');out('guard',4,'Float');
case 'Carrier_ADC16'
    % 直接在量化前注入校准残差、失配和热噪声；过载与电压同步输出。
    inp('readout_V',1);inp('adc_error_lut_in',2);
    sum2('ConverterInput','readout_V','adc_error_lut_in','++');zoh('Hold','ConverterInput');
    scale=2^p.bitsADC/p.spanADC;lim=2^(p.bitsADC-1);
    gain('ToLSB','Hold',scale);roundop('Nearest','ToLSB','round');
    sat('Codes','Nearest',-lim,lim-1);gain('ToVolts','Codes',1/scale);
    op('Logic and Bit Operations/Relational Operator','Outside','Operator','~=');
    wire('Codes','Outside',1);wire('Nearest','Outside',2);conv('Flag','Outside','double');
    a='ToVolts';b='Flag';
    for k=1:p.latency
        n=['Sample' num2str(k)];z=['Clip' num2str(k)];delay(n,a);delay(z,b);a=n;b=z;
    end
    out('adc_V',1,a);out('clip',2,b);
case 'CIC_Decim'
    % 五阶 CIC，输入每拍舍入到 Q24。64位模运算允许积分器回绕，梳状器同字长抵消溢出。
    % 采样相位0，逐级积分采用当前样本，抽取后每级减去一个慢拍历史值。
    auto=false;inp('signal_V',1);zoh('Fast','signal_V');gain('Q24','Fast',2^p.cicQ);
    conv('Integer','Q24','int64');a='Integer';
    for k=1:5
        v=['Acc' num2str(k)];z=['OldAcc' num2str(k)];
        plus(v,'++');wire(a,v,1);delay(z,v);wire(z,v,2);a=v;
    end
    op('Discrete/Zero-Order Hold','Decimate16','SampleTime',str(p.R*p.Ts));wire(a,'Decimate16',1);a='Decimate16';
    for k=1:5
        v=['Comb' num2str(k)];z=['OldComb' num2str(k)];
        delay(z,a);sum2(v,a,z,'+-');a=v;
    end
    conv('ScaledInteger',a,'double');gain('UnityDC','ScaledInteger',2^-p.cicQ/p.R^5);
    out('filtered_V',1,'UnityDC');
case 'IIR_Biquad'
    % 从 CIC 继承慢采样。双二阶节加实极点形成三阶低通，所有延时和反馈逐项显式可查。
    q=ctrlPidPara();inp('signal_V',1);
    plus('Internal','+++');delay('Old1','Internal');delay('Old2','Old1');
    gain('Feedback1','Old1',-q.a1);gain('Feedback2','Old2',-q.a2);
    wire('signal_V','Internal',1);wire('Feedback1','Internal',2);wire('Feedback2','Internal',3);
    gain('B0','Internal',q.b0);gain('B1','Old1',q.b1);gain('B2','Old2',q.b2);
    plus('StageTwo','+++');wire('B0','StageTwo',1);wire('B1','StageTwo',2);wire('B2','StageTwo',3);
    gain('C0','StageTwo',q.c0);delay('OldC','C0');plus('StageThree','+++');
    delay('OldOutput','StageThree');gain('Feedback3','OldOutput',-q.d1);
    wire('C0','StageThree',1);wire('OldC','StageThree',2);wire('Feedback3','StageThree',3);
    out('filtered_V',1,'StageThree');
case 'FastDAC_DEF12'
    % Q24 伏特等于 Q12 码；带通误差反馈，动态估计采用标称 RC，关闭独立静态 INL 表。
    inp('command_V',1);zoh('Latch','command_V');gain('Q24','Latch',2^24);roundop('Word','Q24','round');
    plus('Requested','++---');wire('Word','Requested',1);
    op('Discontinuities/Saturation','Residual','LowerLimit','-4096','UpperLimit','4096');
    delay('H','Residual');delay('G','H');gain('DoubleH','H',2);wire('DoubleH','Requested',2);
    gain('Div14','H',2^-14);gain('Div20','H',2^-20);roundop('Asr14','Div14','floor');roundop('Asr20','Div20','floor');
    wire('Asr14','Requested',3);wire('Asr20','Requested',4);wire('G','Requested',5);
    g=(p.tauRC/p.Ts)*(1-exp(-p.Ts/p.tauRC)); winv=round(g/(1-g)*4096);
    plus('PhysicalCode','+-');delay('Previous','PhysicalCode');sum2('Step','Requested','Previous','+-');
    gain('InverseRC','Step',winv/4096);roundop('Predicted','InverseRC','floor');sum2('Corrected','Requested','Predicted','++');
    gain('Scale','Corrected',2^-12);
    op('Math Operations/Bias','HalfLSB','Bias','.5');wire('Scale','HalfLSB',1);roundop('Nearest','HalfLSB','floor');
    sat('Code','Nearest',-2048,2047);gain('Ideal','Code',4096);
    sum2('CodeChange','Ideal','Previous','+-');gain('HoldLoss','CodeChange',round(g*4096)/4096);
    roundop('Loss','HoldLoss','floor');wire('Ideal','PhysicalCode',1);wire('Loss','PhysicalCode',2);
    sum2('Error','Requested','PhysicalCode','+-');wire('Error','Residual',1);
    gain('Q12toVolts','Ideal',2^-24);gain('Fullscale','Code',2^-11);
    product('Square','Fullscale','Fullscale');product('Cubic','Square','Fullscale');
    gain('INL','Cubic',p.inlLSB*2^-12);sum2('Static','Q12toVolts','INL','++');
    delay('PrevStatic','Static');sum2('Difference','PrevStatic','Static','+-');gain('RCArea','Difference',g);
    gain('Segments','Code',1/64);roundop('Segment','Segments','floor');delay('LastSegment','Segment');
    sum2('Crossing','Segment','LastSegment','+-');sat('Polarity','Crossing',-1,1);
    gain('MajorGlitch','Polarity',p.majorGlitchV);plus('Physical','+++');wire('Static','Physical',1);
    wire('RCArea','Physical',2);wire('MajorGlitch','Physical',3);out('voltage_V',1,'Physical');
otherwise
    error('未知前端模块 %s',kind);
end
if auto,Simulink.BlockDiagram.arrangeSystem(s,'FullLayout','true');end
set_param(s,'ZoomFactor','FitSystem');
    function v=str(x),v=num2str(x,17);end
    function op(lib,n,varargin)
        if ~startsWith(lib,'built-in'),lib=['simulink/' lib];end
        count=numel(find_system(s,'SearchDepth',1,'Type','Block'));
        x0=35+mod(count,9)*135;y0=60+floor(count/9)*95;
        add_block(lib,[s '/' n],'Position',[x0 y0 x0+64 y0+36],varargin{:});
        if ~auto,cicPosition([s '/' n],n);end
    end
    function inp(n,k),op('built-in/Inport',n,'Port',str(k),'PortDimensions','1');end
    function out(n,k,a),op('built-in/Outport',n,'Port',str(k));wire(a,n,1);end
    function wire(a,b,k),add_line(s,[a '/1'],[b '/' num2str(k)],'autorouting','on');end
    function gain(n,a,k),op('Math Operations/Gain',n,'Gain',str(k));wire(a,n,1);end
    function plus(n,sgn),op('Math Operations/Sum',n,'Inputs',sgn,'SaturateOnIntegerOverflow','off');end
    function sum2(n,a,b,sgn),plus(n,sgn);wire(a,n,1);wire(b,n,2);end
    function delay(n,a),op('Discrete/Unit Delay',n,'SampleTime','-1');wire(a,n,1);end
    function zoh(n,a),op('Discrete/Zero-Order Hold',n,'SampleTime',T);wire(a,n,1);end
    function constant(n,x),op('Sources/Constant',n,'Value',str(x));end
    function conv(n,a,k),op('Signal Attributes/Data Type Conversion',n,'OutDataTypeStr',k,'RndMeth','Round','SaturateOnIntegerOverflow','off');wire(a,n,1);end
    function roundop(n,a,k),op('Math Operations/Rounding Function',n,'Operator',k);wire(a,n,1);end
    function sat(n,a,b,c),op('Discontinuities/Saturation',n,'LowerLimit',str(b),'UpperLimit',str(c));wire(a,n,1);end
    function product(n,a,b),op('Math Operations/Product',n);wire(a,n,1);wire(b,n,2);end
    function threshold(n,a,k,d)
        constant([n 'Level'],d);op('Logic and Bit Operations/Relational Operator',[n 'Test'],'Operator',k);
        wire(a,[n 'Test'],1);wire([n 'Level'],[n 'Test'],2);conv(n,[n 'Test'],'double');
    end
end

function cicPosition(b,n)
% 上排快积分、折返抽取、下排慢差分，局部一拍寄存器朝向求和点。
dir='right';w=60;h=32;cy=85;show='on';
switch n
    case 'signal_V',cx=55;w=35;h=18;
    case 'Fast',cx=140;w=42;
    case 'Q24',cx=235;w=72;h=48;
    case 'Integer',cx=345;w=74;
    case 'Decimate16',cx=720;cy=234;dir='left';
    case 'ScaledInteger',cx=1175;cy=335;w=72;
    case 'UnityDC',cx=1305;cy=335;w=96;h=50;
    case 'filtered_V',cx=1425;cy=335;w=36;h=18;
    otherwise
        isComb=contains(n,'Comb');isDelay=startsWith(n,'Old');
        cx=450+180*(str2double(n(end))-1)-95*isComb;cy=85+250*isComb;
        show='off';
        if isDelay
            if isComb,cx=cx-50;else,cx=cx+50;dir='left';end
            cy=cy+70;w=44;h=38;
        else
            w=24;h=24;signs=get_param(b,'Inputs');
            set_param(b,'IconShape','round','Inputs',['|' signs]);
        end
end
set_param(b,'ShowName',show,'Orientation',dir,'Position',[cx-w/2 cy-h/2 cx+w/2 cy+h/2]);
end
