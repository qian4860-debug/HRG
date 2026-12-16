function report=afe83_verify(root)
% 独立数值验证电荷读出、开关时隙、位宽和延时、两种降带滤波以及误差反馈。
% 使用仿真外的标准 Dataset 注入独立端口；所有模型内没有工作区数据块。
if nargin<1,root=fileparts(fileparts(mfilename('fullpath')));end
prior=path;restore=onCleanup(@()path(prior));addpath(fullfile(root,'AFE_ADC'),fullfile(root,'Parameter'));
p=afeConvPara();q=ctrlPidPara();
report=struct('release',version('-release'),'base_fs_Hz',p.fs,'samples_per_frame',p.frame);
for node={'Piezo_CV_AFE','TDM_Switch_Bleed','Carrier_ADC16','CIC_Decim','IIR_Biquad','FastDAC_DEF12'}
    m=node{1};assert(~bdIsLoaded(m));load_system(fullfile(root,'AFE_ADC',[m '.slx']));
    done=onCleanup(@()close_system(m,0));disp(m);
    item=inspect(m); N=6400; ix=(0:N-1)'; dt=p.Ts;
    u=.74*sin(2*pi*ix/800)+.053*cos(2*pi*ix/41); u(1)=0;
    stride=1;lim=2e-11;
    switch m
    case 'Piezo_CV_AFE'
        i=2.2e-6*u;nv=20e-6*sin(ix*.017);input={i,nv};a=exp(-2*pi*p.fcv*dt);
        ideal=filter(p.Rcv*(1-a),[1 -a],i)+nv;ref={min(max(ideal,-p.rail),p.rail)};
    case 'TDM_Switch_Bleed'
        input={ix};k=mod(ix,p.frame);ref={double(k<800),double(k>=800&k<1200),...
            double(k>=1200&k<2800),double(k>=2800)};
        assert(all(ref{1}+ref{2}+ref{3}+ref{4}==1));lim=0;
    case 'Carrier_ADC16'
        a=1.5*u;nv=19e-6*sin(ix*.81);input={a,nv};raw=round((a+nv)*32768);
        clip=max(-32768,min(32767,raw));lag=@(x)[zeros(5,1);x(1:end-5)];
        ref={lag(clip/32768),lag(double(clip~=raw))};lim=0;
    case 'CIC_Decim'
        % 直接五重均值滤波不经积分器，可独立检出模回绕、系数、抽取相位或归一化错误。
        input={u};a=round(u*2^p.cicQ)/2^p.cicQ;
        for z=1:5,a=filter(ones(1,p.R)/p.R,1,a);end
        stride=p.R;ref={a(1:stride:end)};
    case 'IIR_Biquad'
        input={u};dt=p.R*dt;
        b=conv([q.b0 q.b1 q.b2],[q.c0 q.c1]);a=conv([1 q.a1 q.a2],[1 q.d1]);
        ref={filter(b,a,u)};
    case 'FastDAC_DEF12'
        input={.7*u};ref={referenceDAC(input{1},p)};
    end
    time=ix*dt;ds=Simulink.SimulationData.Dataset;
    for j=1:numel(input),ds=ds.addElement(timeseries(input{j},time));end
    in=Simulink.SimulationInput(m);in=in.setExternalInput(ds);
    in=in.setModelParameter('StopTime',num2str(time(end),17));
    o=sim(in);item.maxAbs=0;item.samples=0;
    for j=1:numel(ref)
        val=o.yout.getElement(j).Values;
        assert(isequal(size(val.Data(:)),size(ref{j})),'采样点个数不符 %d 期望 %d',numel(val.Data),numel(ref{j}));
        assert(max(abs(val.Time(:)-time(1:stride:end)))<1e-12);
        e=abs(double(val.Data(:))-ref{j});assert(all(isfinite(e)));
        item.maxAbs=max([item.maxAbs;e]);item.samples=item.samples+numel(e);
    end
    item.limit=lim;item.passed=item.maxAbs<=lim;report.(m)=item;disp(item);
    assert(item.passed,'数值偏差超过容差 %s',m);clear done
end
report.passed=true;
f=fopen(fullfile(root,'tests','afe83_results.json'),'w','n','UTF-8');assert(f>=0);
fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
end

function item=inspect(m)
% 对实际磁盘模型检查所有编译信号尺寸、类型和硬件可见性。
b=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
ban={'Mux','Demux','Selector','Reshape','Concatenate','BusCreator','BusSelector','BusAssignment',...
    'BusToVector','DiscreteFir','LookupNDDirect','MATLABFcn','S-Function','M-S-Function','MATLABSystem',...
    'InterpretedMATLABFcn','FromWorkspace','Goto','From'};
assert(~any(ismember(get_param(b,'BlockType'),ban)));n=0;
feval(m,[],[],[],'compile');finish=onCleanup(@()feval(m,[],[],[],'term'));
for j=1:numel(b)
    w=get_param(b{j},'CompiledPortWidths');widths=[w.Inport(:);w.Outport(:)];assert(all(widths==1));n=n+numel(widths);
    if strcmp(get_param(b{j},'BlockType'),'Gain'),assert(~contains(get_param(b{j},'Multiplication'),'Matrix'));end
    pr=get_param(b{j},'PortHandles');
    for k=[pr.Inport(:);pr.Outport(:)]',assert(strcmp(get_param(k,'CompiledBusType'),'NOT_BUS'));end
end
item=struct('blocks',numel(b),'ports',n,'forbidden',0);
end

function y=referenceDAC(x,p)
% Q12 整数误差仅保留两拍、静态三次非线性和 RC 脉冲面积均在数字估计环路之外。
y=zeros(size(x));h=0;z=0;last=0;v=0;seg=0;
g=(p.tauRC/p.Ts)*(1-exp(-p.Ts/p.tauRC));
for n=1:numel(x)
    w=round(x(n)*2^24)+2*h-floor(h/2^14)-floor(h/2^20)-z;
    corrected=w+floor((w-last)*round(4096*g/(1-g))/4096);
    code=max(-2048,min(2047,floor(corrected/4096+.5)));
    last=code*4096-floor((code*4096-last)*round(g*4096)/4096);
    z=h;h=max(-4096,min(4096,w-last));
    stat=(code+p.inlLSB*(code/2048)^3)/4096;
    y(n)=stat+g*(v-stat)+p.majorGlitchV*sign(floor(code/64)-seg);
    v=stat;seg=floor(code/64);
end
end
