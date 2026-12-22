function plant87_head(g,p,mode)
% 第87号，四个物理电极分立，轴内允许反转或联合差分。继承85D。五电极十态表头，采样率 5.44 MHz。全部状态各自独立一拍寄存。
% 前五口为两轴 DAC 电压、角速率 rad/s、频差 Hz、温度 °C。开关互斥。
% 最后两口为热噪声加速度（归一化 1/s）。电流使用本拍门和拍首电压，随后更新状态。
% x、y 和 dx、dy 分别为归一化位移与归一化速度，供诊断，不作为闭环检测。
par=coeff87(p,mode,'X');
ws=get_param(bdroot(g.s),'ModelWorkspace');
keys=fieldnames(par);
for j=1:numel(keys),assignin(ws,keys{j},par.(keys{j}));end
par=coeff87(p,mode,'Y');
for k=fieldnames(par)',assignin(ws,k{1},par.(k{1}));end
if mode==3,g.block('Terminator','FixedRole');end
g.input({'driveX_V','driveY_V','rate_rad_s','split_Hz','temp_C','driveGate','readGate','bleedGate','thermX','thermY','reverse','chargeX','chargeY'});
if mode==3,g.wire('reverse','FixedRole');end
g.sub('Detuning',@thermal,p);
g.link('Detuning','rate_rad_s','split_Hz','temp_C');
if mode~=3
    for k={'driveGate','readGate','bleedGate'}
        g.op('Terminator',['Fixed_' k{1}],k);
    end
end
for id='XY'
    name=['Dipole' id];g.sub(name,@dipole,p,mode,id);
end
g.sub('Coriolis_and_split',@mechanical,p);
g.link('Coriolis_and_split','DipoleX/2','DipoleY/2','DipoleX/3','DipoleY/3',...
    'Detuning/1','Detuning/2','Detuning/3','Detuning/4');
for id='XY'
    inputs={['drive' id '_V'],['therm' id]};
    if id=='X'
        inputs=[inputs {'Coriolis_and_split/1','Coriolis_and_split/2'}]; %#ok<AGROW>
    else
        inputs=[inputs {'Coriolis_and_split/3','Coriolis_and_split/4'}]; %#ok<AGROW>
    end
    if mode==3,gates={'driveGate','readGate','bleedGate'};else,gates={'reverse'};end
    inputs=[inputs gates {['charge' id]}]; %#ok<AGROW>
    g.link(['Dipole' id],inputs{:});
end
g.output({'senseX_A','senseY_A','x','y','dx','dy'},...
    {'DipoleX/1','DipoleY/1','DipoleX/2','DipoleY/2','DipoleX/3','DipoleY/3'});
end

function thermal(g,p)
% 先抵消名义刚度项，再计算偏移，避免 6800 Hz 公共项直接相减的精度损失。
% mean=(W²-w²+(πΔf)²)/w。主轴取向及两轴科氏极性与第83号一致。
w=2*pi*p.f0;
g.input({'omega','split','temp'});
g.gain('Bryan','omega',4*p.B);
g.constant('Reference_C',25);g.sum('Delta_C','+-','temp','Reference_C');
g.gain('TempCo','Delta_C',w*p.tempSlope);
g.constant('Common',2*pi*p.dfHz);g.sum('Shift','++','TempCo','Common');
g.constant('Nominal',w);g.sum('Actual','++','Nominal','Shift');
g.sum('Pair','++','Actual','Nominal');g.prod('ShiftTerm','Shift','Pair');
g.gain('HalfSplit','split',pi);g.prod('SplitTerm','HalfSplit','HalfSplit');
g.sum('Offset','++','ShiftTerm','SplitTerm');g.gain('Mean','Offset',1/w);
g.prod('Anisotropic','Actual','HalfSplit');
g.gain('Normal','Anisotropic',2*cos(2*p.modalAxis)/w);
g.gain('Shear','Anisotropic',2*sin(2*p.modalAxis)/w);
g.sum('Kx','+-','Mean','Normal');g.sum('Ky','++','Mean','Normal');
g.output({'deltaKx','deltaKy','crossK','spin'},{'Kx','Ky','Shear','Bryan'});
end

function mechanical(g,p)
% 首阶变参数修正。力项 Lq*q+Lv*v 在拍内的两个基函数系数为
% Lq*q+Lv*v 与 Lq*v-Lv*q。压电反力和标称阻尼已经包含在槽核。
g.input({'qx','qy','vx','vy','kx','ky','cross','rate'});
c=2*cos(2*p.dampingAxis)*p.dampingHalfDiff;
s=2*sin(2*p.dampingAxis)*p.dampingHalfDiff;
g.constant('Dxy',s);g.sum('SpinX','+-','rate','Dxy');
g.sum('SpinY','--','rate','Dxy');
for i=1:2
    if i==1,id='x';other='y';ca=-c;else,id='y';other='x';ca=c;end
    for j='CS'
        if j=='C',q='q';v='v';signs='-+++';else,q='v';v='q';signs='-+--';end
        n=@(key)[key upper(id) j];
        g.prod(n('Restore'),['k' id],[q id]);
        g.prod(n('Coupling'),'cross',[q other]);
        g.gain(n('Loss'),[v id],ca);
        g.prod(n('Rotate'),['Spin' upper(id)],[v other]);
        g.sum(n('Force'),signs,n('Restore'),n('Coupling'),n('Loss'),n('Rotate'));
    end
end
g.output({'cx','sx','cy','sy'},{'ForceXC','ForceXS','ForceYC','ForceYS'});
end

function dipole(g,p,mode,id)
% 负端独立检测时，电流为 -Vn/Rread。复用时仅读出槽检测两端差的一半。
names={'dac_V','noise','fc','fs'};
if mode==3,names=[names {'drive','read','bleed'}];else,names=[names {'reverse'}];end
names=[names {'inj'}];
g.input(names);
memory={'Displacement','Velocity','Driver','Positive','Negative'};
for k=1:5
    initial='0';if k==1,initial=['h85' lower(id) '0'];end
    g.block('UnitDelay',memory{k},'SampleTime',num2str(p.Ts,17),'InitialCondition',initial);
end
coef(g,'Hold','Driver','h85k133');coef(g,'Excite','dac_V','h85k136');
g.sum('DriveNext','++','Hold','Excite');g.wire('DriveNext','Driver');
coef(g,'dVp','inj',['injP' id]);coef(g,'dVn','inj',['injN' id]);
g.sum('Vp','++','Positive','dVp');g.sum('Vn','++','Negative','dVn');
if mode==3
    g.sum('Diff','+-','Vp','Vn');g.prod('Sample','Diff','read');g.gain('Meter','Sample',.5);nslot=4;
else
    g.gain('Minus','Vn',-1);
    g.op('Switch','Meter',{'Vp','reverse','Minus'},'Threshold','.5');nslot=2;
end
coef(g,'Current','Meter',['read' id]);
argumentsIn=[memory(1:3) {'Vp','Vn','dac_V','fc','fs','noise'}];
labels={'DriveSlot','ReadSlot','BleedSlot','FloatSlot'};
for j=1:nslot
    if mode~=3,labels{2}='Reverse';end
    g.sub(labels{j},@slotcore,j,id);
    g.link(labels{j},argumentsIn{:});
end
rows=[1 2 4 5];
for j=1:4
    suffix=['/' num2str(j)];source=[labels{1} suffix];
    if mode==3
        suffixName=memory{rows(j)};
        g.op('Switch',['Flush' suffixName],{['BleedSlot' suffix],'bleed',['FloatSlot' suffix]},'Threshold','0.5');
        g.op('Switch',['Sense' suffixName],{['ReadSlot' suffix],'read',['Flush' suffixName]},'Threshold','0.5');
        g.op('Switch',['Update' suffixName],{source,'drive',['Sense' suffixName]},'Threshold','0.5');
        source=['Update' suffixName];
    else
        name=['Choose' memory{rows(j)}];
        g.op('Switch',name,{['Reverse' suffix],'reverse',source},'Threshold','.5');source=name;
    end
    g.wire(source,memory{rows(j)});
end
g.output({'current_A','position','speed'},{'Current','Displacement','Velocity'});
end

function slotcore(g,slot,id)
% 同一端接的状态解。四行分别以独立增益和加法器表达，各系数为模型工作区标量。
names={'q','v','u','vp','vn','dac','Fcos','Fsin','noise'};
g.input(names);outputs={'q_next','v_next','vp_next','vn_next'};
rows=[1 2 4 5];links=cell(1,4);
for i=1:4
    key=['KCL_' outputs{i}];
    g.block('SubSystem',key);a=plant83Graph([g.s '/' key]);a.input(names);
    taps=cell(1,9);
    for j=1:9
        taps{j}=['Scale_' names{j}];
        coef(a,taps{j},names{j},sprintf('h87%sk%d%d%d',id,slot,rows(i),j));
        ordinate=50+64*(j-1);
        set_param([a.s '/' names{j}],'Position',[35 ordinate-7 65 ordinate+7]);
        set_param([a.s '/' taps{j}],'Position',[172 ordinate-19 280 ordinate+19],'ShowName','off');
    end
    a.sum('Accumulate','+++++++++',taps{:});
    a.output({'next'},{'Accumulate'});
    set_param([a.s '/Accumulate'],'Position',[417 18 451 594],'ShowName','off');
    set_param([a.s '/next'],'Position',[549 299 579 313]);
    Simulink.BlockDiagram.routeLine(find_system(a.s,'SearchDepth',1,'FindAll','on','Type','Line'));
    set_param(a.s,'ZoomFactor','FitSystem');
    g.sizeports(key);g.link(key,names{:});links{i}=key;
end
g.output(outputs,links);
end

function coef(g,name,src,value)
g.op('Gain',name,{src},'Gain',value,'Multiplication','Element-wise(K.*u)');
end
