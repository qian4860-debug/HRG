function timing78_sweep(project,folder,workers)
% 第78号，先运行第77号的一阶 PRL 机电闭环，再由独立脚本盲评参考时间与频差估计。
% 下方物理核、噪声和控制函数固定在第77号版本。每条记录仅输出四倍角、归一化S3和二倍相位。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=6
end
t0=tic;
research=fullfile(project,'research');
prior71=fullfile(research,'dac_dyn_rtl_20261207');
mem72=fullfile(research,'dac_memory_20261207');
addpath(prior71,mem72, ...
    fullfile(research,'dac_inl_cal_20261207'), ...
    fullfile(research,'zero_angle_attribution_20261201'), ...
    fullfile(research,'bp_nsd_drive_20261203'), ...
    fullfile(research,'adc_robustness_20261123'), ...
    fullfile(research,'adc_timing_calibration_20261126'), ...
    fullfile(research,'matched_direction_windows_20261130'), ...
    fullfile(research,'three_mode_split_20261113'),'-end');

proto=jsondecode(fileread(fullfile(research,'prl_serial_soc_20261208','timing76_protocol.json')));
prot71=jsondecode(fileread(fullfile(prior71,'timing71_protocol.json')));
prot70=jsondecode(fileread(fullfile(research,'dac_inl_cal_20261207','timing70_protocol.json')));
s65=jsondecode(fileread(fullfile(research,'zero_angle_attribution_20261201','timing65_protocol.json')));
cal62=jsondecode(fileread(fullfile(research,'matched_direction_windows_20261130','timing62_calibration.json')));
bench72=jsondecode(fileread(fullfile(mem72,'timing72_probe1.json')));

% 严格沿用第71-75号冻结的 P4 0.25 uV 离线静态标定表 + Q12 D-EF12 + 跨帧末码补偿配置
lsb12=2^-12;
[profiles70,~,~]=dac70_build_profiles_and_cal(prot70,lsb12);
p4True=profiles70.P4_unseen_segmented_1p0;
codes=(-2048:2047)';
denseMask=(codes>=-512 & codes<=512) | (mod(codes,32)==0) | (codes==-2048) | (codes==2047);
rngS=RandStream('mt19937ar','Seed',prot71.physical_dac_model.static_bench_seed);
obsIdx=find(denseMask);
obsMeas=p4True(obsIdx,:)+(prot71.physical_dac_model.static_bench_noise_uV*1e-6/lsb12)*randn(rngS,numel(obsIdx),2);
dhatFloat=zeros(size(p4True));
for ch=1:2
    dhatFloat(:,ch)=interp1(codes(obsIdx),obsMeas(:,ch),codes,'linear');
end
dhatQ12=round(dhatFloat*4096);

if workers>0 && isempty(gcp('nocreate'))
    parpool('Threads',workers);
end

s12=s65; s12.frames=20400;
seed0=reshape(proto.pillar1_prl_and_joint_2phi.block0_independent_calibration.seed,1,[]);
[cRef,Kref]=timing65_setup(project,s12,25.3125,.05,0,seed0);
Ts=cRef.Ts; pm=prot71.physical_dac_model;
tauR=pm.tau_rise_ns(:)'*1e-9; tauF=pm.tau_fall_ns(:)'*1e-9;
gRTrue=(tauR/Ts).*(1-exp(-Ts./tauR)); gFTrue=(tauF/Ts).*(1-exp(-Ts./tauF));
glVTrue=pm.major_carry_glitch_uV_per_step64(:)'*1e-6;
dcVTrue=pm.dc_pedestal_offset_uV(:)'*1e-6; blRTrue=pm.prev_frame_bleed_ratio(:)';
eNom=prot71.dynamic_bench_calibration.step_cal_errors_pct.nominal(:)'/100;
glErr=prot71.dynamic_bench_calibration.glitch_cal_error_pct(:)'/100;
gRh=gRTrue.*(1+eNom(1:2)); gFh=gFTrue.*(1+eNom(3:4));
qM7=make_qcfg(cRef,Kref,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue);
taps=bench72.tap_q24;
off16=s65.offset_16(:)';

% 首因闭环群时延精确解析提取（零经验拟合：TDM 1200 Ts + 模拟检出群时延 + 模拟驱动重建群时延）
exA=struct('Cs',720e-12,'bleed_R',1/(720e-12/2e-6-1e-10),'dac_bits',14,'adc_span',2,'f0',6800,'carrier_hz',6800,'fs',800*6800);
exB=exA; exB.f0=6801; exB.carrier_hz=6801; exB.fs=800*6801;
cfA=three_mode_split_config('tdm_shared',0,0.05,25.3125,0.24,16,exA);
cfB=three_mode_split_config('tdm_shared',0,0.05,25.3125,0.24,16,exB);
mDet=cfB.detect/cfA.detect; mDrv=cfB.drive/cfA.drive;
tauDet_Ts=-atan2(mDet(3,1),mDet(1,1))/(2*pi)/cfA.Ts;
tauDrv_Ts=-atan2(mDrv(3,1),mDrv(1,1))/(2*pi)/cfA.Ts;
tauEff_Ts=1200.0+tauDet_Ts+tauDrv_Ts;
kLead=tauEff_Ts/6400.0;
fprintf('First-principles tau_eff = 1200 + %.2f + %.2f = %.2f Ts -> kLead = %.8f (Q16=%d)\n', ...
    tauDet_Ts,tauDrv_Ts,tauEff_Ts,kLead,round(kLead*65536));

% 自检：prl_en=false 时逐拍向量化 LCG 与 adc55_stream + adc55_fast_run 零差
Kchk=build_kernel_df0(cRef,off16,0.05,0,0,6800);
assert(norm(Kchk.advance-Kref.advance,'fro')<1e-12 && norm(Kchk.base-Kref.base,'fro')<1e-12);
cChk=base_cfg(cRef,3,seed0,20e-6);
stChk=adc55_stream(cChk);
[fA,~,~,s3A,phA]=adc55_fast_run(cChk,Kref,stChk,false,ones(3,1),false,@(v,h)dac72_memory(v,h,qM7,taps));
[fB,~,s3B,phB]=run_seq_prl(cChk,Kref,ones(3,1),cChk.x0,true,@(v,h)dac72_memory(v,h,qM7,taps),false,kLead);
assert(max(abs(fA(:,4)-fB(:,4)))==0 && max(abs(s3A-s3B))==0 && max(abs(phA-phB))==0,'向量化LCG自检失败');
clear stChk

speeds=[0 .01 -.01];


p=jsondecode(fileread(fullfile(folder,'timing78_protocol.json')));
nf=p.seconds*p.hz;t=(0:nf-1)'/p.hz;times=(0:p.node_period_s:p.seconds)';
ramp=interp1(p.knot_s,p.ramp_s,times);idx=1+round(t/p.node_period_s);
% 一组节点同时改变共模漂移和频差。速度镜像沿用同组物理节点，切换不复位机械状态。
nodes=cell(1,numel(p.profile));
for j=1:numel(nodes)
    nodes{j}=[ramp*p.rates_mHz_s(j,1),50+ramp*p.rates_mHz_s(j,2)];
end
[grid,~,whichNode]=unique(vertcat(nodes{:}),'rows');whichNode=reshape(whichNode,[],numel(nodes));
seq=zeros(nf,numel(p.polarity));
for j=1:numel(p.polarity)
    for k=1:numel(p.motion_mrad_s)
        sel=t>=p.motion_s(k) & t<p.motion_s(k+1);
        seq(sel,j)=find(speeds==p.polarity(j)*p.motion_mrad_s(k));
    end
end
assert(all(seq(:)>0));
% 只构建实际使用的状态转移矩阵，全部种子复用相同机电模型。
access=zeros(nf,3,numel(nodes));
for j=1:numel(nodes),access(:,:,j)=(whichNode(idx,j)-1)*3+seq;end
used=unique(access(:));map=zeros(size(grid,1)*3,1);map(used)=1:numel(used);
bankCell=cell(numel(used),1);
fprintf('Building %d kernels.\n',numel(used));
% 旧机电配置函数内部会调用 addpath，故在主线程建核，轨迹扫描再用线程池。
for j=1:numel(used)
    i=floor((used(j)-1)/3)+1;v=speeds(mod(used(j)-1,3)+1);
    bankCell{j}=build_kernel_df0(cRef,off16,grid(i,2)/1000,v,grid(i,1)/1000,6800);
    if mod(j,40)==0,fprintf('Kernels %d/%d, %.1f s.\n',j,numel(used),toc(t0));end
end
bank=[bankCell{:}];clear bankCell
fprintf('Kernels ready in %.1f s.\n',toc(t0));
for si=1:size(p.seeds,1)
    seed=p.seeds(si,:);cfg=base_cfg(cRef,nf,seed,20e-6);
    for cond=1:numel(nodes)
        order=map(access(:,:,cond));nc=numel(p.angles_deg)*3;
        trace=zeros(nf,3,nc);rows=cell(nc,1);
        parfor (j=1:nc,workers)
            angle=p.angles_deg(floor((j-1)/3)+1);piIndex=mod(j-1,3)+1;
            x0=make_x0(cRef,angle,0);
            [f,st,s3,ph]=run_seq_prl(cfg,bank,order(:,piIndex),x0,true,@(v,h)dac72_memory(v,h,qM7,taps),1,kLead);
            trace(:,:,j)=[f(:,4) s3 ph];
            rows{j}=struct('angle',angle,'polarity',p.polarity(piIndex),'valid',nnz(all(f(:,[5:8 10])==1,2)), ...
                'clips',[st.adc_clip_ticks st.dac_clip_ticks st.drive_quantizer.clipped_samples]);
        end
        save_block(folder,sprintf('timing78_s%d_p%d',si,cond),trace, ...
            struct('profile',p.profile{cond},'frames',nf,'seed',seed,'B',cRef.B,'D',cal62.D,'Z',cal62.Z, ...
            'nodes',nodes{cond},'k_lead',kLead,'rows',[rows{:}]));
        fprintf('Seed %d, profile %d, %.1f s.\n',si,cond,toc(t0));
    end
end
end

% 与第76号保持相同的ADC相位偏移、机电状态推进与模拟检测矩阵。
function [K,cf]=build_kernel_df0(cRef,off16,splitHz,speedMrad,df0Hz,carrHz)
extra=struct('Cs',720e-12,'bleed_R',1/(720e-12/2e-6-1e-10),'dac_bits',14,'adc_span',2, ...
    'f0',6800+df0Hz,'carrier_hz',carrHz,'fs',800*carrHz);
cf=three_mode_split_config('tdm_shared',speedMrad/1000,splitHz,25.3125,0.24,16,extra);
if any(off16)
    ef=extra; ef.fs=16/cf.Ts; ef.allow_adc_underclock=true;
    fine=three_mode_split_config('tdm_shared',speedMrad/1000,splitHz,25.3125,0.24,16,ef);
    nom=cf.pickoff;
    for ax=1:2
        off=off16(ax);
        if off>0, cf.pickoff(ax,:)=nom(ax,:)*fine.As^off;
        elseif off<0, cf.pickoff(ax,:)=nom(ax,:)/(fine.As^(-off)); end
    end
end
cf.periodicCarrier=true; cf.logDecimation=1;
K=adc55_frame_kernel(cf);
K.adcDetect=cRef.detect*cRef.timingIQ;
K.Ts=cf.Ts;
end

function [obs,stats,stokes3,phi2,lead]=run_seq_prl(c,bank,kernelIndex,x0,useNoise,driveQuantizer,prlEn,kLead)
% 向量化逐拍 LCG，prlEn 为 0、1、2 时分别关闭前馈、使用一阶、使用双平滑预测。
nf=numel(kernelIndex);
obs=zeros(nf,10); stokes3=zeros(nf,1); phi2=zeros(nf,1);
adcClips=0; dacClips=0; driveState=[];
valid=(c.validStart-c.senseStart+1):(c.validEnd-c.senseStart);
nVal=numel(valid); noise=c.p.adc_noise_rms;
aL=uint64(1664525); bL=uint64(1013904223); mask32=uint64(4294967295);
[aVal0,bVal0]=lcg_pow(aL,bL,c.validStart);
[aFrm,bFrm]=lcg_pow(aL,bL,c.frame);
aVec=zeros(nVal,1,'uint64'); bVec=zeros(nVal,1,'uint64');
aVec(1)=uint64(1); bVec(1)=uint64(0);
for k=2:nVal
    aVec(k)=bitand(aL*aVec(k-1),mask32);
    bVec(k)=bitand(aL*bVec(k-1)+bL,mask32);
end
s1=uint64(c.p.noise_seed); s2=bitand(uint64(c.p.noise_seed)+uint64(1),mask32);
x=x0; cmd=c.startCommand; seen=false; lost=false; ang=0; last=0; lastIdx=0;
prevPh2=0; dph2F=0; smooth2=0;lead=zeros(nf,1);
scaleNoise=sqrt(12)*noise;
K=bank(1); adcDetect=c.detect;
for j=1:nf
    ki=kernelIndex(j);
    if ki~=lastIdx
        lastIdx=ki; K=bank(ki);
        adcDetect=c.detect; if isfield(K,'adcDetect'), adcDetect=K.adcDetect; end
    end
    first=(j-1)*c.frame;
    raw=K.drive*reshape(cmd,2,2)';
    dacClips=dacClips+nnz(any(raw<c.dacMin | raw>c.dacMax,2));
    [u,driveState]=driveQuantizer(raw,driveState);
    s=K.base*x+K.input*reshape(u',[],1);
    clean=reshape(K.cv*s,2,[])';
    input=clean(valid,:);
    if useNoise && noise~=0
        s1v=bitand(aVal0*s1+bVal0,mask32);
        s2v=bitand(aVal0*s2+bVal0,mask32);
        input(:,1)=input(:,1)+scaleNoise*(double(bitand(aVec*s1v+bVec,mask32))/4294967296.0-0.5);
        input(:,2)=input(:,2)+scaleNoise*(double(bitand(aVec*s2v+bVec,mask32))/4294967296.0-0.5);
        s1=bitand(aFrm*s1+bFrm,mask32);
        s2=bitand(aFrm*s2+bFrm,mask32);
    end
    clip=any(input<c.adcMin | input>c.adcMax,2);
    adcClips=adcClips+nnz(clip);
    if useNoise
        a=min(c.adcMax,max(c.adcMin,round(input/c.adcStep)*c.adcStep));
    else
        a=input;
    end
    iq=adcDetect*(2/c.n)*reshape(a'*K.sense,[],1);
    stokes3(j)=2*(iq(1)*iq(4)-iq(2)*iq(3))/max(dot(iq,iq),realmin);
    ii76=iq(1)^2+iq(2)^2; qq76=iq(3)^2+iq(4)^2;
    phi2(j)=atan2(2*(iq(1)*iq(3)+iq(2)*iq(4)),ii76-qq76);
    cleanIQ=c.detect*(2/c.n)*reshape(clean(valid,:)'*K.sense,[],1);
    [az,usable,energy]=local_az(iq,c); usable=usable && ~any(clip);
    [maz,mok]=local_az(K.motion*s,c); [caz,cok]=local_az(cleanIQ,c);
    accept=usable && ~lost;
    if accept
        if seen
            dph2=atan2(sin(phi2(j)-prevPh2),cos(phi2(j)-prevPh2));
            dph2F=dph2F+(dph2-dph2F)/64.0;
        end
        prevPh2=phi2(j);
        I=iq(1:2); Q=iq(3:4); phi=phi2(j)/2;
        R=[cos(phi) -sin(phi);sin(phi) cos(phi)]; principal=[I Q]*R;
        e=principal(:,1)/max(norm(principal(:,1)),1e-9);
        fs=-(c.gamma+c.agc*(1-sqrt(energy)))*e; fc=-c.quad*principal(:,2);
        if prlEn
            % 对照仅在驱动端增加第二级平滑和外推。读出角纹波仍使用原标定对应的一阶量。
            smooth2=smooth2+(dph2F-smooth2)/64;
            pred=dph2F;
            if prlEn==2,pred=2*dph2F-smooth2;end
            lead(j)=kLead*pred;phiCmd=phi+lead(j);
            Rc=[cos(phiCmd) -sin(phiCmd);sin(phiCmd) cos(phiCmd)];
        else
            Rc=R;
        end
        f=c.forceScale*[fc fs]*Rc'; cmd=c.drive*f(:);
        if seen, delta=az-last; ang=ang-atan2(sin(delta),cos(delta))/(4*c.B); end
        seen=true; last=az;
    else
        cmd=c.startCommand; lost=lost||seen;
    end
    obs(j,:)=[(first+c.validEnd+c.adcLatency)*c.Ts,maz,caz,az,mok,cok,usable,accept,ang,seen&&~lost];
    x=K.advance*s;
end
stats=struct('adc_clip_ticks',adcClips,'dac_clip_ticks',dacClips,'scored_frames',nf,'drive_quantizer',driveState);
end

% 二进制幂跳步推进，与基准相同的两路ADC噪声用于全部配对。
function [ap,bp]=lcg_pow(a,b,steps)
mask32=uint64(4294967295);
ap=uint64(1); bp=uint64(0); ac=a; bc=b; n=uint64(steps);
while n>0
    if bitand(n,uint64(1))==1
        ap=bitand(ap*ac,mask32); bp=bitand(bp*ac+bc,mask32);
    end
    bc=bitand(bc*(ac+uint64(1)),mask32);
    ac=bitand(ac*ac,mask32); n=bitshift(n,-1);
end
end

function [az,valid,energy]=local_az(iq,c)
% 用双轴Stokes分量计算四倍驻波角，能量或线性度过低时拒绝更新。
i=iq(1:2); q=iq(3:4); mag=i.^2+q.^2; s=mag(1)-mag(2); m=2*(i(1)*i(2)+q(1)*q(2));
energy=dot(i,i)+dot(q,q); az=atan2(m,s);
valid=energy>=c.minEnergy && hypot(s,m)>=c.minLinearity*energy;
end

function c=base_cfg(cRef,nf,seed,noiseRms)
% 物理ADC为16位、2 Vpp。DAC为12位，驱动前置标度沿用基准。
c=cRef; c.duration=nf/1700;
c.p.noise_seed=seed(1); c.p.adc_dither_seeds=seed(2:3)';
c.p.dac_bits=12; c.dacStep=2^-12;
c.p.adc_bits=16; c.adcStep=2/2^16; c.adcMin=-1; c.adcMax=1-c.adcStep;
c.p.adc_noise_rms=noiseRms; c.p.adc_dither_lsb_rms=0;
end

function x0=make_x0(cRef,beta,phi0)
% 初始驻波角输入为度，载波相位为弧度。两种前馈使用相同的初始条件。
th0=deg2rad(2*beta); q0=[cos(th0);sin(th0)];
x0=zeros(size(cRef.x0)); x0(1:2)=q0*cos(phi0); x0(3:4)=-q0*sin(phi0);
end

function save_block(folder,name,trace,meta)
% 小端双精度，逐条保存三列时序。写完波形后再更新描述文件。
prefix=fullfile(folder,name);
fid=fopen([prefix '.bin'],'w','ieee-le'); assert(fid>=0);
c1=onCleanup(@()fclose(fid));
assert(fwrite(fid,trace,'double')==numel(trace)); clear c1
tmp=tempname(folder); fid=fopen(tmp,'w','n','UTF-8'); assert(fid>=0);
c2=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(meta)); clear c2
[ok,msg]=movefile(tmp,[prefix '.json'],'f'); assert(ok,msg);
end

function qcfg=make_qcfg(c,K0,p4True,dhatQ12,gRh,gFh,tauR,tauF,glVTrue,glErr,dcVTrue,blRTrue)
% 物理误差表与独立标定表分开，保留非对称建立、进位毛刺和跨帧残留。
qcfg=struct('step',2^-12,'project',(2/c.n)*K0.drive', ...
    'delta_true',p4True,'dhat_q12',dhatQ12,'cal_en',true,'dyn_en',true,'glitch_cal_en',true, ...
    'gamma_rise_q12',round(gRh*4096),'gamma_fall_q12',round(gFh*4096), ...
    'ginv_rise_q12',round((gRh./(1-gRh))*4096),'ginv_fall_q12',round((gFh./(1-gFh))*4096), ...
    'glitch_q12',round((glVTrue.*(1+glErr)/(2^-12))*4096), ...
    'phys_settling_en',true,'phys_glitch_en',true,'phys_leakage_en',true, ...
    'tau_rise_s',tauR,'tau_fall_s',tauF,'major_carry_glitch_V',glVTrue, ...
    'dc_offset_V',dcVTrue,'bleed_ratio',blRTrue, ...
    'leakage_decay_vec',exp(-((0:c.n-1)'*c.Ts)/10e-6),'Ts',c.Ts);
end
