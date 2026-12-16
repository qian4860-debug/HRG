function r=waParamSweep(fHz,tempC,useParallel)
% 成对扫描实际 Piezo_CV_AFE.slx。任意一列可为标量，笛卡尔积可在调用前使用 ndgrid。
% 每次施加 0.1 µA 正弦小信号，除去启动后按同频正交最小二乘拟合复跨阻。
% 默认串行。第三个参数为 true 时改用 parsim 启动并行任务。
if nargin<3,useParallel=false;end
root=fileparts(fileparts(mfilename('fullpath')));
oldPath=path;resumePath=onCleanup(@()path(oldPath));
addpath(fullfile(root,'Parameter'),fullfile(root,'AFE_ADC'));
p=afeConvPara();m='Piezo_CV_AFE';
validateattributes(fHz,{'numeric'},{'nonempty','real','finite','positive','<',p.fs/2});
validateattributes(tempC,{'numeric'},{'nonempty','real','finite'});
fHz=double(fHz(:));tempC=double(tempC(:));
if isscalar(fHz),fHz=repmat(fHz,size(tempC));end
if isscalar(tempC),tempC=repmat(tempC,size(fHz));end
assert(isequal(size(fHz),size(tempC)),'频率和温度应逐对给定，也可固定其中一项。');
rho=1+p.tempco*(tempC-25);assert(all(rho>0&rho*p.Rcv*1e-7<p.rail),'跨阻非正或已削顶。');
a=exp(-2*pi*p.fcv*p.Ts./rho);b=p.Rcv*rho.*(1-a);
assert(~bdIsLoaded(m),'请关闭已打开的 Piezo_CV_AFE 再从磁盘验证。');
load_system(fullfile(root,'AFE_ADC',[m '.slx']));finish=onCleanup(@()close_system(m,0));
K=numel(fHz);amp=1e-7;skip=ceil(-36./log(a));N=skip+max(128,ceil(5*p.fs./fHz));
for j=1:K
    t=(0:N(j)-1)'*p.Ts;
    ds=Simulink.SimulationData.Dataset;
    ds=ds.addElement(timeseries(amp*sin(2*pi*fHz(j)*t),t));
    ds=ds.addElement(timeseries(zeros(size(t)),t));
    obj=Simulink.SimulationInput(m);
    obj=obj.setExternalInput(ds);
    obj=obj.setModelParameter('StopTime',num2str(t(end),17));
    obj=obj.setBlockParameter([m '/Pole'],'Gain',num2str(a(j),17));
    inputs(j)=obj.setBlockParameter([m '/Transimpedance'],'Gain',num2str(b(j),17)); %#ok<AGROW>
end
if useParallel
    results=parsim(inputs,'ShowProgress','off','StopOnError','on');
else
    for j=1:K,results(j)=sim(inputs(j));end %#ok<AGROW>
end
for j=1:K
    v=results(j).yout.getElement(1).Values;
    idx=skip(j)+1:N(j);w=2*pi*fHz(j)*v.Time(idx);
    y=double(v.Data(idx));M=[sin(w(:)) cos(w(:))];
    fit=M\y(:);H=(fit(1)+1i*fit(2))/amp;
    exact=p.gainTrim*b(j)/(1-a(j)*exp(-1i*2*pi*fHz(j)*p.Ts));
    r(j)=struct('frequency_Hz',fHz(j),'temp_C',tempC(j),'gain_V_per_A',abs(H),...
        'phase_deg',angle(H)*180/pi,'fit_samples',numel(idx),...
        'relative_error',abs(H/exact-1),'fit_rms_V',sqrt(mean((y(:)-M*fit).^2))); %#ok<AGROW>
end
end
