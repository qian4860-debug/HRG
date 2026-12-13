function timing75_native(folder)
% 第75号零脚本纯标准库原生 Simulink 模型 (hrg_ramp75_native.slx)。
% 实现：零斜坡滞后双半窗一阶线性趋势 I/Q(S3) (3*H2 - H1) + Fisher 可观测度融合 +
%       双源新息故障剔除 + 816 帧保护 + 9 项 (4θ,2φ) 偏置率 + 严格因果校正方位角积分。
% 输入 6 路标量 [az4(rad), S3, phi2(rad), ref_f(mHz), ref_valid(0/1), raw_angle(rad)]，
% 输出 4 路标量 [held_f(mHz), ready(0/1), bias_rate(rad/s), angle_corr(rad)]。
% 全程零 MATLAB Function / S-Function / FromWorkspace；冷加载 40,800 帧双向斜坡与共模漂移对拍。
arguments
    folder (1,:) char = fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
p74=fullfile(fileparts(folder),'obs_split_comp_20261208');
cal=jsondecode(fileread(fullfile(p74,'timing74_fit.json')));
wS3=cal.s3; if size(wS3,1)~=5, wS3=wS3'; end
wB2=cal.bias_2d_compact; if size(wB2,1)~=9, wB2=wB2'; end

m='hrg_ramp75_native';
file=wa82_parameters(m,folder);
load_system(file);
guard=onCleanup(@()close_system(m,0));
ws=get_param(m,'ModelWorkspace');
assignin(ws,'minS',cal.min_sensitivity);
assignin(ws,'taperSpan',cal.taper_high_sensitivity-cal.min_sensitivity);
% 线性趋势端点估计方差 = 5 * 箱式方差 -> J_IQ 系数按 1/5 定标
assignin(ws,'cIQLin',408/(5*(cal.sigma_s3_frame^2)));
assignin(ws,'jRefConst',1/(cal.sigma_ref_mHz^2));
assignin(ws,'gateMHz',1.2);
assignin(ws,'nomS3',wS3(:,2)');
assignin(ws,'slopeS3',((wS3(:,3)-wS3(:,1))/12)');
assignin(ws,'b0_2d',wB2(:,2)');
assignin(ws,'b1_2d',((wB2(:,3)-wB2(:,1))/12)');
assignin(ws,'b2_2d',((wB2(:,3)+wB2(:,1)-2*wB2(:,2))/72)');
% 单一 408 抽头 FIR 直接实现 3*H2 - H1：前 204 拍权重 +3，后 204 拍权重 -1！
assignin(ws,'linFir',[3*ones(1,204), -ones(1,204)]);
save_system(m,file); clear guard
load_system(file); guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
bl=find_system(m,'LookUnderMasks','all','Type','Block');
assert(~any(ismember(get_param(bl,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));

% 5 组冷启动对拍：24 s ±1.0 mHz/s 双向三角斜坡 (36.5625° & 9.375° 盲角) + 12 s 共模 +200 mHz 漂移 + 故障注入
cases={
    struct('name','ramp1p0_tri_36p5625','file','timing75_b1_ramp','nf',40800,'field','profile','val','ramp_1p0_tri','ang',36.5625,'pol',1,'fault','clean')
    struct('name','ramp1p0_tri_blind9p375','file','timing75_b1_ramp','nf',40800,'field','profile','val','ramp_1p0_tri','ang',9.375,'pol',0,'fault','clean')
    struct('name','ramp1p0_tri_fault_stealth','file','timing75_b1_ramp','nf',40800,'field','profile','val','ramp_1p0_tri','ang',19.125,'pol',0,'fault','stealth_5mrad')
    struct('name','df0_200mHz_19p125','file','timing75_b2_commondrift','nf',20400,'field','df0_mHz','val',200,'ang',19.125,'pol',1,'fault','clean')
    struct('name','df0_200mHz_blind9p375','file','timing75_b2_commondrift','nf',20400,'field','df0_mHz','val',200,'ang',9.375,'pol',0,'fault','clean')
};

results=[]; totalF=0;
for k=1:numel(cases)
    cs=cases{k};
    meta=jsondecode(fileread(fullfile(folder,[cs.file '.json'])));
    rows=meta.rows;
    if ischar(cs.val)
        j=find(strcmp({rows.(cs.field)},cs.val) & [rows.angle]==cs.ang & [rows.polarity]==cs.pol,1);
    else
        j=find([rows.(cs.field)]==cs.val & [rows.angle]==cs.ang & [rows.polarity]==cs.pol,1);
    end
    assert(~isempty(j),'Native75 case not found');
    nf=cs.nf;
    fp=fopen(fullfile(folder,[cs.file '.bin']),'r','ieee-le'); assert(fp>=0);
    g=onCleanup(@()fclose(fp));
    assert(fseek(fp,(j-1)*nf*3*8,'bof')==0);
    x3=fread(fp,[nf 3],'double'); clear g
    rawAng=-unwrap(x3(:,1))/(4*meta.B);

    t=(0:nf-1)';
    if nf==40800
        ts=t/1700;
        truth=round((45+max(0,min(10,ts-2))-max(0,min(10,ts-12)))*4)/4;
    else
        truth=round((45+0.5*(t/1700))*4)/4;
    end
    refF=make_ref(truth,cs.fault);
    refV=double(isfinite(refF)); refIn=refF; refIn(~isfinite(refIn))=0;

    [fM,okM,bM,aM]=split75_estimate(x3(:,1),x3(:,2),x3(:,3),refF,rawAng,cal,true,1.2);
    in=Simulink.SimulationInput(m);
    in=in.setModelParameter('StopTime',num2str(nf-1));
    o=wa82_sim(in.setExternalInput([t x3 refIn refV rawAng]));
    y=o.yout;
    assert(isequal(size(y),[nf 4]));
    eF=max(abs(y(:,1)-fM)); eOk=max(abs(y(:,2)-double(okM)));
    eB=max(abs(y(:,3)-bM)); eA=max(abs(y(:,4)-aM));
    av=100*mean(y(3401:end,2));
    fprintf('NATIVE75 %-25s | errF=%.2e mHz | errOk=%d | errB=%.2e | errAng=%.2e rad | av=%.1f%%\n', ...
        cs.name,eF,eOk,eB,eA,av);
    assert(eF<1e-9 && eOk==0 && eB<1e-12 && eA<1e-11,'原生Simulink 75对拍失败');
    totalF=totalF+nf;
    results=[results; struct('name',cs.name,'frames',nf,'max_err_held_mHz',eF,'max_err_ready',eOk, ...
        'max_err_bias_rad_s',eB,'max_err_ang_rad',eA,'avail_pct',av)]; %#ok<AGROW>
end
out=struct('model',m,'blocks_checked',numel(bl),'total_frames',totalF,'cases',results,'passed',true);
fid=fopen(fullfile(folder,'timing75_native.json'),'w','n','UTF-8'); assert(fid>=0);
cOut=onCleanup(@()fclose(fid)); fprintf(fid,'%s\n',jsonencode(out)); clear cOut
disp('NATIVE75_ALL_PASS');
end
function refF=make_ref(truth,fault)
HZ=1700; N=numel(truth);
idx=213:425:N;
ph=[0;cumsum(truth(1:end-1))]*(2*pi/(1000*HZ));
rngS=RandStream('mt19937ar','Seed',759901);
vals=ph(idx)+30e-6*randn(rngS,numel(idx),1);
if strcmp(fault,'stealth_5mrad'), vals(25)=vals(25)+0.005; end
refF=nan(N,1);
for k=2:numel(idx)
    f=(vals(k)-vals(k-1))*HZ*1000/(2*pi*425);
    refF(idx(k):min(N,idx(k)+424))=f;
end
end
