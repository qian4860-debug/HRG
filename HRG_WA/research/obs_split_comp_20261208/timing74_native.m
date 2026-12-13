function timing74_native(folder)
% 第74号零脚本纯标准库原生 Simulink 观测与融合支路 (hrg_split74_native.slx)。
% 每步 1 帧 (1/1700 s)，输入 5 路标量 [az4(rad), S3, phi2(rad), ref_f(mHz), ref_valid(0/1)]。
% 输出 3 路标量 [保持频差 held(mHz), 可用标志 ready(0/1), 2D静止偏置率 bias_rate(rad/s)]。
% 全程零 MATLAB Function / S-Function / FromWorkspace；冷加载多工况对拍并核验误差 < 1e-9 mHz。
arguments
    folder (1,:) char = fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
m='hrg_split74_native';
file=wa82_parameters(m,folder);
load_system(file);
guard=onCleanup(@()close_system(m,0));
cal=jsondecode(fileread(fullfile(folder,'timing74_fit.json')));
wS3=cal.s3; if size(wS3,1)~=5, wS3=wS3'; end
wB2=cal.bias_2d_compact; if size(wB2,1)~=9, wB2=wB2'; end

ws=get_param(m,'ModelWorkspace');
assignin(ws,'minS',cal.min_sensitivity);
assignin(ws,'taperSpan',cal.taper_high_sensitivity-cal.min_sensitivity);
assignin(ws,'cIQ',408/(cal.sigma_s3_frame^2));
assignin(ws,'jRefConst',1/(cal.sigma_ref_mHz^2));
assignin(ws,'gateMHz',1.2);
assignin(ws,'nomS3',wS3(:,2)');
assignin(ws,'slopeS3',((wS3(:,3)-wS3(:,1))/12)');
assignin(ws,'b0_2d',wB2(:,2)');
assignin(ws,'b1_2d',((wB2(:,3)-wB2(:,1))/12)');
assignin(ws,'b2_2d',((wB2(:,3)+wB2(:,1)-2*wB2(:,2))/72)');
save_system(m,file); clear guard
% 冷加载并严格核验零脚本 / 零黑盒约束
load_system(file); guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
bl=find_system(m,'LookUnderMasks','all','Type','Block');
assert(~any(ismember(get_param(bl,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));

% 8 条代表性冷启动对拍：复现(45/50/55)、双盲角(9.375°/54.375°)、参考三类故障注入、留出角(19.125°)
t=(0:20399)';
cases={
    struct('name','replay_25_45mHz','block',1,'angle',25.3125,'split',45,'pol',1,'fault','clean')
    struct('name','replay_36_55mHz','block',1,'angle',36.5625,'split',55,'pol',0,'fault','clean')
    struct('name','blind_9p375_55mHz','block',4,'angle',9.375,'split',55,'pol',0,'fault','clean')
    struct('name','blind_54p375_55mHz','block',4,'angle',54.375,'split',55,'pol',1,'fault','clean')
    struct('name','holdout_19_55mHz','block',5,'angle',19.125,'split',55,'pol',-1,'fault','clean')
    struct('name','fault_drop_obs','block',1,'angle',36.5625,'split',55,'pol',0,'fault','drop')
    struct('name','fault_jump_obs','block',1,'angle',36.5625,'split',55,'pol',0,'fault','jump_0p2')
    struct('name','fault_stealth5mrad_obs','block',1,'angle',36.5625,'split',55,'pol',0,'fault','stealth_5mrad')
};

results=[];
for k=1:numel(cases)
    cs=cases{k};
    meta=jsondecode(fileread(fullfile(folder,sprintf('timing74_b%d.json',cs.block))));
    rows=meta.rows;
    j=find([rows.angle]==cs.angle & [rows.split]==cs.split & [rows.polarity]==cs.pol,1);
    assert(~isempty(j),'Case row not found');
    fp=fopen(fullfile(folder,sprintf('timing74_b%d.bin',cs.block)),'r','ieee-le'); assert(fp>=0);
    g=onCleanup(@()fclose(fp));
    assert(fseek(fp,(j-1)*20400*3*8,'bof')==0);
    x3=fread(fp,[20400 3],'double'); clear g

    % 构造与 Python 同源的参考输入（从保存的参考或按确定性规则生成）
    truth=50*ones(20400,1); truth(8501:end)=cs.split;
    refF=make_ref_for_native(truth,cs.fault);
    refValid=double(isfinite(refF));
    refIn=refF; refIn(~isfinite(refIn))=0;

    [fMat,okMat,bMat]=split74_estimate(x3(:,1),x3(:,2),x3(:,3),refF,cal,'fisher_2D',1.2);
    in=Simulink.SimulationInput(m);
    o=wa82_sim(in.setExternalInput([t x3 refIn refValid]));
    y=o.yout;
    assert(isequal(size(y),[20400 3]));
    errF=max(abs(y(:,1)-fMat));
    errOk=max(abs(y(:,2)-double(okMat)));
    errB=max(abs(y(:,3)-bMat));
    availPost=100*mean(y(8501:end,2));
    fprintf('NATIVE74 %-22s | errF=%.2e mHz | errOk=%d | errB=%.2e rad/s | availPost=%.1f%%\n', ...
        cs.name,errF,errOk,errB,availPost);
    assert(errF<1e-9 && errOk==0 && errB<1e-12,'原生Simulink与MATLAB参考失配');
    results=[results; struct('name',cs.name,'max_err_held_mHz',errF,'max_err_ready',errOk, ...
        'max_err_bias_rad_s',errB,'avail_post_pct',availPost)]; %#ok<AGROW>
end

out=struct('model',m,'blocks_checked',numel(bl),'total_frames',numel(cases)*20400,'cases',results,'passed',true);
fid=fopen(fullfile(folder,'timing74_native.json'),'w','n','UTF-8'); assert(fid>=0);
cOut=onCleanup(@()fclose(fid)); fprintf(fid,'%s\n',jsonencode(out)); clear cOut
disp('NATIVE74_ALL_PASS');
end
function refF=make_ref_for_native(truth,fault)
% 与 split74.py 同周期(425帧, 起点212)的确定性参考激励，用于 Simulink vs MATLAB 冷启动零差对拍
HZ=1700; N=numel(truth);
idx=213:425:N; % 1-based equivalent of 0-based 212:425:N-1
ph=[0;cumsum(truth(1:end-1))]*(2*pi/(1000*HZ));
rngS=RandStream('mt19937ar','Seed',749901);
vals=ph(idx)+30e-6*randn(rngS,numel(idx),1);
if strcmp(fault,'drop'), vals(21)=NaN;
elseif strcmp(fault,'jump_0p2'), vals(21)=vals(21)+0.2;
elseif strcmp(fault,'stealth_5mrad'), vals(21)=vals(21)+0.005;
end
refF=50*ones(N,1);
for k=2:numel(idx)
    f=(vals(k)-vals(k-1))*HZ*1000/(2*pi*425);
    eIdx=min(N,idx(k)+424);
    refF(idx(k):eIdx)=f;
end
end
