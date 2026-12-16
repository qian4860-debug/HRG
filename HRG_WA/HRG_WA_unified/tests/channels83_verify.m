function report=channels83_verify()
% 用独立标量激励比对连续图拆出的驱动、解调、能量正交和温度刚度四组原生算术。
% 仿真外以 Dataset 为每个顶层端口提供独立的时间戳。所有在线连线均为实标量。
root=fileparts(fileparts(mfilename('fullpath')));
old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
addpath(fullfile(root,'Parameter'));
p=piezoHeadPara();a=afeConvPara();q=ctrlPidPara();
n=(0:2*p.frame-1)';slow=n(1:a.R:end);ref=2*pi*p.f0*n/p.fs;
sn=sin(ref);cs=cos(ref);gate=double(n>=157 & (n<1100 | n>=1620));
ix=.83+.07*sin(.06*slow);iy=.4*sin(.018*slow);qx=.1*cos(.01*slow);qy=.09*sin(.02*slow);
report=struct('release',version('-release'),'source','WA_DigitalGyro_Continuous','fs_Hz',p.fs);
folders={'drive','sense','orthogonal','tempcomp'};
models={'PRL_Drive','PRL_Demod','PRL_EnergyQuad','ThermalAxes'};
for k=1:4
    m=models{k};assert(~bdIsLoaded(m),'需要关闭 %s 后从磁盘载入',m);
    load_system(fullfile(root,folders{k},[m '.slx']));
    cl=onCleanup(@()close_system(m,0)); ts=n*p.Ts; outTime=ts;
    switch k
        case 1
            inputs={ix,iy,qx,qy,sn,cs,gate};lim=1e-12;
            % 两路控制量由慢拍保持到载波时钟，命令和实际电压都受驱动门控。
            g=-4*pi*p.f0*p.q0/(p.b*p.driveGain);
            drive=@(u,v)gate.*dac(g*gate.*(repelem(u,a.R).*sn+repelem(v,a.R).*cs),a);
            expected={drive(ix,qx),drive(iy,qy)};
        case 2
            vx=.4*sn-.12*cs;vy=-.11*sn+.23*cs;
            inputs={vx,vy,sn,cs,gate};lim=2e-11;outTime=slow*p.Ts;
            f=@(u)demod(gate.*u,p,a,q);
            expected={f(vx.*sn),f(vy.*sn),f(vx.*cs),f(vy.*cs)};
        case 3
            inputs={ix,iy,qx,qy};lim=1e-12;outTime=slow*p.Ts;
            e=ix.^2+iy.^2+qx.^2+qy.^2;orth=2*(ix.*qy-iy.*qx);
            h=pi*p.f0/p.Q+2*pi*p.energyBW*(1-e);z=2*pi*p.quadBW*orth;
            expected={h.*ix-z.*qy,h.*iy+z.*qx,h.*qx+z.*iy,h.*qy-z.*ix,e,orth};
        case 4
            % 直接由两主轴特征值和旋转角重建刚度矩阵，覆盖正负频差与温度扫描。
            temp=linspace(-40,85,numel(n))';split=.05*cos(.006*n);
            inputs={temp,split};lim=1e-9;
            w=2*pi*p.f0;center=w*(1+p.tempSlope*(temp-25))+2*pi*p.dfHz;
            k1=(center-pi*split).^2/w;k2=(center+pi*split).^2/w;
            c=cos(p.modalAxis);s=sin(p.modalAxis);
            expected={c^2*k1+s^2*k2,s^2*k1+c^2*k2,c*s*(k2-k1)};
    end
    ds=Simulink.SimulationData.Dataset;
    for i=1:numel(inputs)
        ti=ts;if numel(inputs{i})==numel(slow),ti=slow*p.Ts;end
        ds=ds.addElement(timeseries(inputs{i},ti));
    end
    simin=Simulink.SimulationInput(m);result=sim(simin.setExternalInput(ds));
    assert(result.yout.numElements==numel(expected));maxError=0;
    for i=1:numel(expected)
        v=result.yout.getElement(i).Values;
        assert(isequal(size(v.Time(:)),size(outTime)) && max(abs(v.Time(:)-outTime))<1e-12);
        delta=abs(double(v.Data(:))-expected{i});assert(all(isfinite(delta)));
        maxError=max([maxError;delta]);
    end
    fprintf('%s max abs error %.12g\n',m,maxError);assert(maxError<=lim);
    report.(m)=struct('inputs',numel(inputs),'outputs',numel(expected),...
        'samples',numel(outTime)*numel(expected),'max_abs_error',maxError,'limit',lim);
    clear cl
end
report.passed=true;
fid=fopen(fullfile(root,'tests','channels83_results.json'),'w','n','UTF-8');assert(fid>0);
closeFile=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end

function y=demod(x,p,a,q)
% 五级直接滑动均值、零相位抽取、预畸变三阶低通，以及延迟一慢拍的帧平均。
x=round(x*2^a.cicQ)/2^a.cicQ;
for k=1:5,x=filter(ones(1,a.R)/a.R,1,x);end
v=filter(conv([q.b0 q.b1 q.b2],[q.c0 q.c1]),conv([1 q.a1 q.a2],[1 q.d1]),x(1:a.R:end));
L=p.frame/a.R;z=filter(ones(L,1)/L,1,v);
y=[0;z(1:end-1)]*(2*sqrt(1+(p.f0/a.fcv)^2)/(2*pi*p.f0*p.q0*a.Rcv));
end

function y=dac(x,a)
% 按 Q12 码的整数误差反馈递推，再施加三次静态非线性、RC 面积和主进位毛刺。
y=zeros(size(x));h=0;z=0;last=0;v=0;seg=0;
g=(a.tauRC/a.Ts)*(1-exp(-a.Ts/a.tauRC));
for i=1:numel(x)
    w=round(x(i)*2^24)+2*h-floor(h/2^14)-floor(h/2^20)-z;
    cmd=w+floor((w-last)*round(4096*g/(1-g))/4096);
    code=min(2047,max(-2048,floor(cmd/4096+.5)));
    last=code*4096-floor((code*4096-last)*round(g*4096)/4096);
    z=h;h=min(4096,max(-4096,w-last));
    stat=(code+a.inlLSB*(code/2048)^3)/4096;
    y(i)=stat+g*(v-stat)+a.majorGlitchV*sign(floor(code/64)-seg);
    v=stat;seg=floor(code/64);
end
end
