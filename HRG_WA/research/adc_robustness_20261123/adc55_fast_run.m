function [obs,stats,codes,stokes3,phi2]=adc55_fast_run(c,K,stream,capture,kernelIndex,captureInputs,driveQuantizer)
% 帧内保持命令，分块计算每个物理采样后闭合原模型的AGC、正交控制及导航环。
% stream 四列依次为 X/Y 单位 RMS 电压噪声、X/Y 单位 RMS 抖动。无扰动可传 []。
% codes 使用 ADC 有效窗物理时序和 DAC 驱动窗时序，均为有符号码；仅对拍时分配。
% 可选 kernelIndex 为每帧使用的机电矩阵编号。帧界切换外加角速率时保留物理、控制和导航状态。
% 可选 driveQuantizer(raw,state) 只在物理驱动窗推进 DAC 量化器；其余时隙持有状态。
% 第73号可选观测。仅用ADC反演的双轴I/Q构造有符号正交量，不接入控制器或机电真值。
% 第74号可选观测 phi2=2*phi=atan2(2*(I·Q),|I|^2-|Q|^2)，仅从ADC解调I/Q计算，不回写控制器。
if nargout>=4,stokes3=[];end
if nargout>=5,phi2=[];end
customDrive=nargin>=7 && ~isempty(driveQuantizer);driveState=[];
if nargin<4,capture=false;end
% 逐码定位时可同时记录量化前电压。常规扫描及原有码流接口不分配这些额外数组。
if nargin<6,captureInputs=false;end
assert(~captureInputs || capture);
N=round(c.duration/c.Ts)+1;
nf=max(0,floor((N-1-c.validEnd-c.adcLatency)/c.frame)+1);
assert(c.validEnd+c.adcLatency<c.frame && c.validStart>=c.senseStart);
dither=c.p.adc_dither_lsb_rms*c.adcStep; noise=c.p.adc_noise_rms;
bank=K;
if nargin<5
    assert(isscalar(bank)); kernelIndex=ones(nf,1);
else
    assert(numel(kernelIndex)==nf && all(ismember(kernelIndex(:),1:numel(bank))));
end
if noise~=0 || dither~=0, assert(size(stream,1)>=N && size(stream,2)==4);end
if nargout>=4,stokes3=zeros(nf,1);end
if nargout>=5,phi2=zeros(nf,1);end
obs=zeros(nf,10);codes=struct(); if capture
    codes.adc=zeros(nf*c.n,2);codes.dac=zeros(nf*c.n,2);
    if captureInputs
        codes.adc_input_V=zeros(nf*c.n,2);codes.dac_input_V=zeros(nf*c.n,2);
    end
end
adcClips=0;dacClips=0; maxv=0;minv=Inf;maxPos=-Inf;
connected=c.senseStart+(0:c.validEnd-c.senseStart-1);
valid=(c.validStart-c.senseStart+1):(c.validEnd-c.senseStart);
x=c.x0;cmd=c.startCommand; seen=false; lost=false; ang=0; last=0; lastIndex=0;
for j=1:nf
    if kernelIndex(j)~=lastIndex
        lastIndex=kernelIndex(j); K=bank(lastIndex);
        % 相位校准只作用于量化链。干净 C/V 使用原增益，换速时不重置噪声序列或累积角。
        adcDetect=c.detect;
        if isfield(K,'adcDetect'),adcDetect=K.adcDetect;end
    end
    % 原模型本帧的采样延迟不穿越下次驱动窗，按来源采样时钟可消去空拍 FIFO。
    first=(j-1)*c.frame; raw=K.drive*reshape(cmd,2,2)';
    dacClips=dacClips+nnz(any(raw<c.dacMin | raw>c.dacMax,2));
    if customDrive
        [u,driveState]=driveQuantizer(raw,driveState);
    else
        u=min(c.dacMax,max(c.dacMin,round(raw/c.dacStep)*c.dacStep));
    end
    s=K.base*x+K.input*reshape(u',[],1); clean=reshape(K.cv*s,2,[])';
    analog=clean;
    if noise~=0,analog=analog+noise*stream(first+connected+1,1:2);end
    if dither~=0,analog=analog+dither*stream(first+connected+1,3:4);end
    maxPos=max(maxPos,max(analog,[],'all'));minv=min(minv,min(analog,[],'all'));
    maxv=max(maxv,max(abs(analog),[],'all')); input=analog(valid,:);
    clip=any(input<c.adcMin | input>c.adcMax,2);adcClips=adcClips+nnz(clip);
    a=min(c.adcMax,max(c.adcMin,round(input/c.adcStep)*c.adcStep));
    if capture
        ix=(j-1)*c.n+(1:c.n); codes.dac(ix,:)=u/c.dacStep;codes.adc(ix,:)=a/c.adcStep;
        if captureInputs
            codes.adc_input_V(ix,:)=input;codes.dac_input_V(ix,:)=raw;
        end
    end
    iq=adcDetect*(2/c.n)*reshape(a'*K.sense,[],1);
    if nargout>=4
        stokes3(j)=2*(iq(1)*iq(4)-iq(2)*iq(3))/max(dot(iq,iq),realmin);
    end
    if nargout>=5
        ii74=iq(1)^2+iq(2)^2; qq74=iq(3)^2+iq(4)^2;
        phi2(j)=atan2(2*(iq(1)*iq(3)+iq(2)*iq(4)),ii74-qq74);
    end
    cleanIQ=c.detect*(2/c.n)*reshape(clean(valid,:)'*K.sense,[],1);
    [az,usable,energy]=azimuth(iq,c);usable=usable&&~any(clip);
    [maz,mok]=azimuth(K.motion*s,c);[caz,cok]=azimuth(cleanIQ,c);
    accept=usable && ~lost;
    if accept
        I=iq(1:2);Q=iq(3:4);phi=atan2(2*dot(I,Q),dot(I,I)-dot(Q,Q))/2;
        R=[cos(phi) -sin(phi);sin(phi) cos(phi)]; principal=[I Q]*R;
        e=principal(:,1)/max(norm(principal(:,1)),1e-9);
        fs=-(c.gamma+c.agc*(1-sqrt(energy)))*e; fc=-c.quad*principal(:,2);
        f=c.forceScale*[fc fs]*R';cmd=c.drive*f(:);
        if seen,delta=az-last;ang=ang-atan2(sin(delta),cos(delta))/(4*c.B);end
        seen=true;last=az;
    else
        cmd=c.startCommand;lost=lost||seen;
    end
    obs(j,:)=[(first+c.validEnd+c.adcLatency)*c.Ts,maz,caz,az,mok,cok,usable,accept,ang,seen&&~lost];
    x=K.advance*s;
end
stats=struct('adc_clip_ticks',adcClips,'dac_clip_ticks',dacClips,'peak_V',maxv, ...
    'min_margin_V',min(c.adcMax-maxPos,minv-c.adcMin),'scored_frames',nf);
if customDrive,stats.drive_quantizer=driveState;end
end

function [az,valid,energy]=azimuth(iq,c)
% 机械状态、干净 C/V 和量化 I/Q 采用同一 Stokes 四倍角与质量判据。
i=iq(1:2);q=iq(3:4); mag=i.^2+q.^2; s=mag(1)-mag(2);m=2*(i(1)*i(2)+q(1)*q(2));
energy=dot(i,i)+dot(q,q);az=atan2(m,s);valid=energy>=c.minEnergy && hypot(s,m)>=c.minLinearity*energy;
end
