function report=feedthrough85(project,dest)
% 使用正常闭环产生的两路真实模拟 DAC 时序，离线分离纯电气直通。
% 固定这一输入，对电极 KCL 用叠加原理：只去掉 -H*dq/dt，保留端间互容、开关、
% 泄放和驱动级状态。正常运行中不改变机械轨迹或反馈。比较量位于 ADC 量化前。
% 三个测量臂分别为全读出矩形窗、只取后半窗、独立电气副本相消加双周期 Hann 投影。
% C/V 未量化电压的等效载波峰值按双轴 I/Q 范数作跨帧 RMS；不把低于 1 LSB 的
% 理论压制比外推为可测结果。附加记录电流范数以区分模拟抵消与窗口效应。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,dest=fullfile(root,'tests','feedthrough85.json');end
prior=path;restore=onCleanup(@()path(prior)); %#ok<NASGU>
u=fullfile(project,'HRG_WA_unified');
for key={'Parameter','tests','Heading','sense'}
    addpath(fullfile(u,key{1}),fullfile(root,key{1}));
end
p=carrier85_params();p.frames=850;p.adcRms=0;p.thermalRMS=0;p.tempRate=0;
assert(p.arm==2 && p.tempC==25 && p.trim==1);
a=afeConvPara();lsb=a.spanADC/2^a.bitsADC;
report=struct('release',version('-release'),'frames',p.frames,'fs_Hz',p.fs,'analogVoltageLSB',lsb,...
    'driveSource','Closed-loop actual gated DEF12 DAC waveform, common across replay arms at fixed mode and Cc',...
    'scope','Linear analog feedthrough only; pre-quantization, same drive, no motion-current term, no injected random noise',...
    'voltageMetric','RMS across frames of two-axis complex peak carrier coefficient at CV; 1 LSB is a screening flag, not a sensor floor',...
    'currentMetric','RMS of two-axis current norm over all ticks in interval, including disabled readout',...
    'config',p);
k=0;
for mode=1:3
    for cc=0:2
        p.cc=cc*1e-12;
        [r,x,y]=carrier85_matlab(p,mode);
        [ix,iy]=current(x,y,p,mode);
        k=k+1;
        periods={'start','steady'};slices={1:425,681:850};
        q=struct('mode',mode,'cc_pF',cc,'clips',sum(r.clips),'lastE',r.E(end),...
            'peakDacX_V',max(abs(x)),'peakDacY_V',max(abs(y)));
        cases={'baseline','blank','windowOnly','nominal','negative','stressed'};
        for j=1:numel(cases)
            % 名义副本使用闭环本身的 Cc 标定误差。另考查相反偏差和组合元件失配。
            branch=cases{j};ex=ix;ey=iy;
            if j>=4
                pred=p;
                if j==5,pred.calError=-p.calError;end
                if j==6
                    pred.cp=1.01*p.cp;
                    pred.tauBleed=1.01*p.tauBleed;
                    pred.tauDrive=1.01*p.tauDrive;
                end
                pred.cc=p.cc*(1+pred.calError);
                [rx,ry]=current(x,y,pred,mode);
                ex=ix-rx;ey=iy-ry;
            end
            [vc,ic]=project85(ex,ey,p,mode,min(j-1,2),a);
            for t=1:2
                period=periods{t};frames=slices{t};
                voltage=sqrt(mean(vc(frames)));ampere=sqrt(mean(ic(frames)));
                summary=struct('cvIQ_V',voltage,'input_A',ampere);
                if j==1
                    summary.atLeastOneLSB=voltage>=lsb;
                else
                    ref=q.(period).baseline;
                    summary.cvReduction_dB=ratio85(ref.cvIQ_V,voltage);
                    summary.currentReduction_dB=ratio85(ref.input_A,ampere);
                end
                q.(period).(branch)=summary;
            end
        end
        report.rows(k)=q;
        fprintf('mode=%d Cc=%g pF tail IQ %.3g to %.3g V, reduction %.4g dB\n',...
            mode,cc,q.steady.baseline.cvIQ_V,q.steady.nominal.cvIQ_V,q.steady.nominal.cvReduction_dB);
    end
end
if ~isempty(dest)
    f=fopen(dest,'w','n','UTF-8');assert(f>=0);guard=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end

function d=ratio85(x,y)
% 两个输入均为零时，衰减未定义，写入 JSON null。
if x>0 && y>0,d=20*log10(x/y);else,d=NaN;end
end

function [ix,iy]=current(x,y,p,mode)
% 固定速度为零的纯电气支路，独立构造电导和电容矩阵，按完整连续 KCL 作精确 ZOH。
% 离线只保存六个状态，不计算机械或检测反馈。槽切换时不重置电压。
K=zeros(3,4,3);C=[p.cp+p.cc -p.cc;-p.cc p.cp+p.cc];
for slot=1:3
    if mode~=3
        d=[1;0];r=[0;1];b=0;
    else
        d=ones(2,1)*(slot==1);r=ones(2,1)*(slot==2);b=double(slot==3);
    end
    conductance=d/p.rOn+r/p.rRead+b*(p.cp/p.tauBleed-p.g0)+p.g0;
    M=zeros(4);M(1,[1 4])=[-1 1]/p.tauDrive;
    M(2:3,1:3)=C\[d.*[1;-1]*p.driveGain/p.rOn,-diag(conductance)];
    D=expm(p.Ts*M);K(:,:,slot)=D(1:3,:);
end
ix=zeros(size(x));iy=zeros(size(y));
driveX=0;posX=0;negX=0;driveY=0;posY=0;negY=0;
for f=1:p.frames
    for n=0:p.frame-1
        i=(f-1)*p.frame+n+1;
        if mode~=3
            s=1;ix(i)=-negX/p.rRead;iy(i)=-negY/p.rRead;
        elseif n<800
            s=1;
        elseif n>=1200 && n<2800
            s=2;ix(i)=(posX-negX)*(.5/p.rRead);iy(i)=(posY-negY)*(.5/p.rRead);
        else
            s=3;
        end
        nextX=K(2,1,s)*driveX+K(2,2,s)*posX+K(2,3,s)*negX+K(2,4,s)*x(i);
        nextY=K(2,1,s)*driveY+K(2,2,s)*posY+K(2,3,s)*negY+K(2,4,s)*y(i);
        negX=K(3,1,s)*driveX+K(3,2,s)*posX+K(3,3,s)*negX+K(3,4,s)*x(i);
        negY=K(3,1,s)*driveY+K(3,2,s)*posY+K(3,3,s)*negY+K(3,4,s)*y(i);
        posX=nextX;posY=nextY;
        driveX=K(1,1,s)*driveX+K(1,4,s)*x(i);driveY=K(1,1,s)*driveY+K(1,4,s)*y(i);
    end
end
end

function [voltage2,current2]=project85(ix,iy,p,mode,arm,a)
% 解析 C/V，小信号线性分解不经过模拟削顶或量化。保留与实际 ADC 完全一致的5拍延迟。
n=(0:p.frame-1)';m=n-a.latency;w=ones(p.frame,1);
if mode>1
    w=double(m>=1200 & m<2800);
    if arm==1,w=2*double(m>=2000 & m<2800);end
    if arm==2,w=w.*(1-cos(2*pi*(m-1200)/1600));end
end
h=(2/sum(w))*exp(-1i*2*pi*n/800).*w;
rho=1+a.tempco*(p.tempC-25);pole=exp(-2*pi*a.fcv*p.Ts/rho);
project=@(i) h.'*reshape(filter([zeros(1,a.latency),a.Rcv*rho*(1-pole)],[1 -pole],i),p.frame,[]);
voltage2=abs(project(ix)).^2+abs(project(iy)).^2;
current2=mean(reshape(ix.^2+iy.^2,p.frame,[]),1);
end
