function plant83_head(g,p)
% 五电极表头。A、C 为 X 轴的正负端，B、D 为 Y 轴的正负端，COM 固定为零。
% 各状态独立 1/s。机械位移、速度、电极电压和四级 AAF 均使用 five_config 的标度。
g.input({'driveX_V','driveY_V','rate_rad_s','split_Hz','temp_C','reuse','driveGate','readGate',...
    'bleedGate','thermX','thermY'});
g.sub('Modes',@mechanical,p);
for axis=1:2
    if axis==1,n='X';q='Modes/1';v='Modes/3';else,n='Y';q='Modes/2';v='Modes/4';end
    g.sub(['Port' n],@port,p,axis);
    g.link(['Port' n],['drive' n '_V'],q,v,'reuse','driveGate','readGate','bleedGate');
end
g.link('Modes','PortX/1','PortY/1','rate_rad_s','split_Hz','temp_C','thermX','thermY');
g.output({'senseX_A','senseY_A','x','y','dx','dy','thxX_V','thxY_V'},...
    {'PortX/2','PortY/2','Modes/1','Modes/2','Modes/3','Modes/4','PortX/3','PortY/3'});
end

function mechanical(g,p)
% 位移 q/q0，速度 dq/(w*q0)。旋转项的 4BΩ 来自二阶模态角与物理驻波角的二倍关系。
g.input({'vxElectrode','vyElectrode','rate','split','temp','noiseX','noiseY'});
w=2*pi*p.f0; phi=2*p.betaDeg*pi/180;
g.integrate('X',cos(phi));g.integrate('Y',sin(phi));
g.integrate('Vx',0);g.integrate('Vy',0);
g.gain('dx','Vx',w);g.gain('dy','Vy',w);g.wire('dx','X');g.wire('dy','Y');
g.sub('ThermalAxes',@thermal,p);g.link('ThermalAxes','temp','split');
g.gain('Bryan','rate',4*p.B);
c=cos(2*p.dampingAxis);s=sin(2*p.dampingAxis);
for axis=1:2
    if axis==1,id='x';other='y';sgn=1;signs='+--+-++';else,id='y';other='x';sgn=-1;signs='+----++';end
    n=@(str)[str id];
    g.gain(n('piezo'),['v' id 'Electrode'],p.b/(w*p.q0));
    g.prod(n('restore'),['ThermalAxes/' num2str(axis)],upper(id));
    g.gain(n('damping'),['V' id],2*(pi*p.f0/p.Q+sgn*c*p.dampingHalfDiff));
    g.prod(n('coriolis'),'Bryan',['V' other]);
    g.gain(n('crossLoss'),['V' other],2*s*p.dampingHalfDiff);
    g.prod(n('crossK'),'ThermalAxes/3',upper(other));
    g.sum(n('accel'),signs,n('piezo'),n('restore'),n('damping'),n('coriolis'),n('crossLoss'),n('crossK'),['noise' upper(id)]);
    g.wire(n('accel'),['V' id]);
end
g.output({'posX','posY','velX','velY'},{'X','Y','Vx','Vy'});
end

function thermal(g,p)
% 完整刚度特征值 (W±πΔf)^2 随温度、共模频移、频差分别变化。
g.input({'temperature','splitHz'});
w=2*pi*p.f0;
g.gain('shift','temperature',w*p.tempSlope);
g.constant('base',w+2*pi*p.dfHz-25*w*p.tempSlope);
g.sum('W','++','base','shift');
g.gain('HalfSplit','splitHz',pi);
g.prod('Wsq','W','W');g.prod('Dsq','HalfSplit','HalfSplit');
g.sum('square','++','Wsq','Dsq');g.gain('meanK','square',1/w);
g.prod('wd','W','HalfSplit');
g.gain('axial','wd',2*cos(2*p.modalAxis)/w);
g.gain('shear','wd',2*sin(2*p.modalAxis)/w);
g.sum('Kx','+-','meanK','axial');g.sum('Ky','++','meanK','axial');
g.output({'xx','yy','minusXY'},{'Kx','Ky','shear'});
end

function port(g,p,axis)
% 每对电极有两个独立端电压。驱动、读出及泄放只改变电导，不重置连续状态。
% 连续与分时不复用时正组永久接驱动，负组永久接检测，仅在数字域门控。
g.input({'uDAC','q','vel','shared','drive','read','bleed'});
g.integrate('Udrv',0);g.sum('error','+-','uDAC','Udrv');
g.gain('pole','error',1/p.tauDrive);g.wire('pole','Udrv');
g.integrate('Vpos',0);g.integrate('Vneg',0);
g.sub('Switches',@gates,p);g.link('Switches','shared','drive','read','bleed');
g.sub('ElectrodeKCL',@charge,p);
g.link('ElectrodeKCL','Udrv','vel','Vpos','Vneg','Switches/1','Switches/2','Switches/3','Switches/4','Switches/5');
g.wire('ElectrodeKCL/1','Vpos');g.wire('ElectrodeKCL/2','Vneg');
vs=2*pi*p.f0*p.q0*p.rRead;
g.sum('dipole','+-','Vpos','Vneg');g.gain('volts','dipole',vs);
g.prod('ip','Vpos','Switches/3');g.prod('in','Vneg','Switches/4');
g.sum('diff','+-','ip','in');g.prod('sample','diff','Switches/6');
g.gain('readCurrent','sample',vs/p.rRead);
% 同步保留旧核四级抗混叠电荷输出，以便仅对机电和观测核做等输入比对。
g.sub('ReadoutMonitor',@aaf4,p);
g.link('ReadoutMonitor','q','Vpos','Vneg','Switches/3','Switches/4','Switches/6');
g.output({'modalV','currentA','thxV'},{'volts','readCurrent','ReadoutMonitor'});
if axis==1,label='X';else,label='Y';end
set_param(g.s,'Description',['Axis ' label '   Electrical coordinates referred to COM']);
end

function gates(g,p) %#ok<INUSD>
g.input({'reuse','drive','read','bleed'});
g.constant('one',1);g.sum('fixed','+-','one','reuse');
g.prod('drive2','reuse','drive');g.prod('read1','reuse','read');
g.prod('bleedBoth','reuse','bleed');g.sum('drive1','++','fixed','drive2');
g.sum('read2','++','fixed','read1');
g.gain('half','reuse',.5);g.sum('weight','+-','one','half');
g.output({'dp','dn','rp','rn','b','gain'},{'drive1','drive2','read1','read2','bleedBoth','weight'});
end

function charge(g,p)
% C dv/dt = Gd*(u-v) - (Gr+Gb+G0)*v - H*dq/dt。
% C 的对角元为 Cp+Cc，非对角为 -Cc。下方以标量两项显式求逆，保留极间直通。
g.input({'u','vel','vp','vn','dp','dn','rp','rn','b'});
vs=2*pi*p.f0*p.q0*p.rRead;
g.gain('driveV','u',p.driveGain/vs);g.gain('motion','vel',1/p.rRead);
g.gain('bleed','b',p.cp/p.tauBleed-p.g0);g.constant('leak',p.g0);
g.sum('base','++','leak','bleed');
for j={'p','n'}
    id=j{1};a=@(str)[str id];
    if id=='p',diff='+-';sign='+';else,diff='--';sign='-';end
    g.sum(a('err'),diff,'driveV',a('v'));
    g.prod(a('gateD'),a('err'),a('d'));g.gain(a('arg'),a('gateD'),1/p.rOn);
    g.gain(a('read'),a('r'),1/p.rRead);g.sum(a('load'),'++','base',a('read'));
    g.prod(a('loss'),a('load'),a('v'));
    if sign=='+',s='+--';else,s='+-+';end
    g.sum(a('net'),s,a('arg'),a('loss'),'motion');
end
den=p.cp*(p.cp+2*p.cc);a=(p.cp+p.cc)/den;b=p.cc/den;
g.gain('directP','netp',a);g.gain('directN','netn',a);
g.gain('crossP','netn',b);g.gain('crossN','netp',b);
g.sum('dvP','++','directP','crossP');g.sum('dvN','++','directN','crossN');
g.output({'positive','negative'},{'dvP','dvN'});
end

function aaf4(g,p)
% 与旧核一致的静态 C/V 监测输出。主闭环由独立电流 C/V 通路产生。
g.input({'q','vp','vn','rp','rn','weight'});
vs=2*pi*p.f0*p.q0*p.rRead;
g.sum('pair','+-','vp','vn');g.gain('cc','pair',p.cc*vs/p.q0);
for i={'p','n'}
    side=i{1};n=@(s)[s side];
    g.gain(n('shunt'),n('v'),p.cp*vs/p.q0);
    if side=='p',s='---';else,s='+-+';end
    g.sum(n('qt'),s,'q',n('shunt'),'cc');g.prod(n('gate'),n('qt'),n('r'));
    prev=n('gate');
    for k=1:4
        z=[side num2str(k)];g.integrate(z,0);
        g.sum(['diff' z],'+-',prev,z);g.gain(['bw' z],['diff' z],2*pi*p.aafHz);
        g.wire(['bw' z],z);prev=z;
    end
end
g.sum('out','+-','p4','n4');g.prod('selected','out','weight');
g.gain('thx','selected',p.q0*1e10);
g.output({'voltage'},{'thx'});
end
