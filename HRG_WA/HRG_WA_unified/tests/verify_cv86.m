function report=verify_cv86(dest)
% 独立考察C/V校准观测可迁移范围。包含快速温变、真实信号幅度变化、支路失配及冻结。
% 所有真值仅构建激励和离线评分，模型数字控制器只能访问延迟量化的参考复数。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,dest=fullfile(root,'tests');end
if ~isfolder(dest),mkdir(dest);end
p=carrier85_params();a=afeConvPara();m='CV_Pilot86';
assert(~bdIsLoaded(m));load_system(fullfile(root,'AFE_ADC',[m '.slx']));
done=onCleanup(@()close_system(m,0)); %#ok<NASGU>
N=1701;t=(0:N-1)'*p.Ts*p.frame;
theta=0.94+1.7*t;phi=0.12+0.9*sin(2*pi*1.1*t);
amp=0.8+0.11*cos(2*pi*3*t)+0.03*sin(2*pi*11*t);
mx=amp.*cos(theta).*exp(1i*phi);my=amp.*sin(theta).*exp(1i*phi);
names={'cold','room','hot','ramp','step','gainError','lagError','loss','frozenAfterWarmup','unequalAxes'};
for k=1:numel(names)
    temp=85+0*t;trim=1;lag=0;axisError=0;
    if k==1,temp=-40+0*t;end
    if k==2,temp=25+0*t;end
    if k==4,temp=-40+125*t;end
    if k==5 || k==9,temp=25+60*double(t>=.4);end
    if k==6,trim=1.03;end
    if k==7,lag=.02;end
    if k==8,trim=0;end
    if k==10,axisError=.02;end
    tempRef=temp;if k==9,tempRef(:)=25;end
    h=response(p,a,temp)/response(p,a,25);
    x=mx.*h*(1+axisError);y=my.*h*(1-axisError);
    % 标量外部端口，数据集只做试验容器。总图从解调器直接取数。
    input={real(x),real(y),imag(x),imag(y),tempRef};
    s=Simulink.SimulationData.Dataset;
    for j=1:5
        ts=timeseries(input{j},t);s=s.addElement(setinterpmethod(ts,'zoh'));
    end
    in=Simulink.SimulationInput(m);in=in.setExternalInput(s);
    in=in.setModelParameter('StopTime',num2str(t(end),17));
    levels=320e-9*a.Rcv*trim*[cos(lag) sin(lag) cos(lag) sin(lag)];
    g={'Dc','Ds','Sc','Ss'};
    for j=1:4
        in=in.setBlockParameter([m '/Reference_CV/' g{j}],'Gain',num2str(levels(j),17));
    end
    v=sim(in);native=zeros(N,7);
    for j=1:7
        z=v.yout{j}.Values;assert(max(abs(z.Time(:)-t))<1e-12);
        native(:,j)=double(z.Data(:));
    end
    q=p;q.pilotTrim=trim;q.pilotLag=lag;pred=zeros(N,7);st=[];
    for j=1:N
        [ix,iy,qx,qy,r,ph,ok,st]=cv86_step(real(x(j)),real(y(j)),imag(x(j)),imag(y(j)),tempRef(j),q,st);
        pred(j,:)=[ix iy qx qy r ph ok];
    end
    err=max(abs(native-pred),[],'all');assert(err<1e-10);
    assert(isequal(native(:,7),pred(:,7)) && all(isfinite(native),'all'));
    xc=native(:,1)+1i*native(:,3);yc=native(:,2)+1i*native(:,4);
    ratio=sqrt(abs(xc).^2+abs(yc).^2)./amp;
    phase=angle(xc.*conj(mx)+yc.*conj(my));
    beta=.25*angle((abs(xc).^2-abs(yc).^2+2i*real(xc.*conj(yc))).*exp(-2i*theta));
    mask=t>=.10;
    if k==5 || k==9,mask=t>=.5;end
    tail=max(abs(ratio(mask)-1));
    ii=find(abs(ratio-1)>1e-4,1,'last');
    if isempty(ii),ms=0;elseif ii==N,ms=NaN;else,ms=1000*t(ii+1);end
    cases(k)=struct('name',names{k},'frames',N,'maxAbs',err,'validFrames',sum(native(:,7)),...
        'rawPeak_pct',100*max(abs(sqrt(abs(x(mask)).^2+abs(y(mask)).^2)./amp(mask)-1)),...
        'residualPeak_pct',100*tail,'phasePeak_mrad',1e3*max(abs(phase(mask))),...
        'rimPeak_urad',1e6*max(abs(beta(mask))),'settle100ppm_ms',ms); %#ok<AGROW>
end
assert(all([cases(1:3).residualPeak_pct]<.001));
assert(cases(8).validFrames==0 && cases(9).validFrames==N-1);
assert(cases(9).residualPeak_pct>5 && cases(10).rimPeak_urad>1e3);
meter=pilotADC(p,a);
report=struct('release',version('-release'),'frequency_Hz',p.fs,'frame_Hz',p.fs/p.frame,...
    'frames',N*numel(names),'maxNativeError',max([cases.maxAbs]),'sampleSeries',cases,'sampledPilot',meter);
f=fopen(fullfile(dest,'pilot86.json'),'w','n','UTF-8');assert(f>=0);
closeFile=onCleanup(@()fclose(f)); %#ok<NASGU>
fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));disp(struct2table(cases));disp(struct2table(meter));
end

function y=response(p,a,t)
r=1+a.tempco*(t-25);pole=exp(-2*pi*a.fcv*p.Ts./r);
y=r.*(1-pole)./(1-pole*exp(-2i*pi*p.f0*p.Ts));
end

function metrics=pilotADC(p,a)
% 另用逐拍单极点、16位ADC、投影复算独立参考通道。已知采样延时由同步振荡器对齐。
% 模拟输出不经过物理机械支路。仅以实测残差检验帧均值近似，不采用低噪声理想ADC。
stream=RandStream('mt19937ar','Seed',860312);
n=(0:p.frame-1)';u=sin(2*pi*p.f0*p.Ts*n);q=cos(2*pi*p.f0*p.Ts*n);
delta=a.spanADC*2^(-a.bitsADC);N=512;
for k=1:4
    if k<=3,levels=[-40 25 85];temp=levels(k)+zeros(N,1);
    else,temp=linspace(-40,85,N)';end
    observed=zeros(N,1);analog=observed;prior=0;
    ideal=320e-9*a.Rcv*response(p,a,temp);
    for j=1:N
        r=1+a.tempco*(temp(j)-25);pole=exp(-2*pi*a.fcv*p.Ts/r);
        v=filter(320e-9*a.Rcv*r*(1-pole),[1 -pole],u,pole*prior);prior=v(end);
        noisy=v+p.adcRms*randn(stream,p.frame,1);assert(max(abs(noisy))<a.spanADC/2);
        word=delta*round(noisy/delta);
        analog(j)=2/p.frame*sum(v.*(u+1i*q));observed(j)=2/p.frame*sum(word.*(u+1i*q));
    end
    stable=2:N;raw=abs(analog(stable)-ideal(stable));diff=abs(observed(stable)-ideal(stable));
    metrics(k)=struct('first_C',temp(1),'last_C',temp(end),'frames',N,'adcRms_V',p.adcRms,...
        'maxAnalog_uV',1e6*max(raw),'maxDigitized_uV',1e6*max(diff),...
        'rmsDigitized_uV',1e6*sqrt(mean(diff.^2))); %#ok<AGROW>
end
assert(max([metrics(1:3).maxAnalog_uV])<1e-6);
assert(max([metrics.rmsDigitized_uV])<5);
end
