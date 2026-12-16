function report=verify84_blind(project,cache,dest)
% 独立核验非整窗三臂配对、中心频率辅助通道与缺测/失步/高噪声对照。
% 读取原始物理状态和机制只发生在这里，评分数值不回传判别器。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1||isempty(project),project=fileparts(root);end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA84_blind');end
if nargin<3,dest=fullfile(root,'tests','blind84_evidence.json');end
prev=path;cleanup=onCleanup(@()path(prev)); %#ok<NASGU>
addpath(fullfile(root,'fixtures'));
report=struct('scope','Synthetic 26-state TDM lab, external phase discriminator model only',...
    'release',version('-release'),'rows',12,'physicalRuns',36,'fs_Hz',1700,...
    'framesPerRun',20400,'firstStart',5375,'resetStart',12680,'firstWidth',365,...
    'resetWidth',515,'firstAbs_mHz',1.25,'resetAbs_mHz',1.75,'delays',[0 20]);
names={'refValidIn','refStrobe','refSeq','refT0','refT1','sourceStatus','fRef'};
maxErr=0; maxLag=0; nMatched=0; maxSnap=0;
for row=1:report.rows
    v=load(fullfile(cache,sprintf('blind84_%02d.mat',row)));m=v.m;
    assert(m.stateCount==26 && m.frames==20400 && ~any(m.clips,'all') && all(m.valid==m.frames));
    assert(m.startTick==report.firstStart && m.resetTick==report.resetStart);
    assert(m.firstWidth==report.firstWidth && m.resetWidth==report.resetWidth);
    assert(m.amp==(-1)^(row+1)*1.25 && m.resetAmp==-1.75*sign(m.amp));
    assert(isequal(v.data(1:m.startTick,:,1),v.data(1:m.startTick,:,2),v.data(1:m.startTick,:,3)));
    assert(isequal(v.split(:,1),v.split(:,3)) && isequal(v.df(:,1),v.df(:,2)));
    assert(all(v.split(:,1)==50) && all(v.df(:,1)==200));
    assert(isequal(v.phases(:,2),v.phases(:,3)));
    truth1=mean(reshape(v.split(v.endpoint(1)+1:v.endpoint(end),2),425,[]),1)';
    sig=RandStream('mt19937ar','Seed',m.phaseSeed);
    noise=30e-6*randn(sig,numel(v.endpoint),1);
    reconstructed=diff(v.phases(:,2)-noise)*1000/(2*pi*.25);
    err=max(abs(reconstructed-truth1));assert(err<1e-9);maxErr=max(maxErr,err);
    for lag=report.delays
        a=case84_blind(project,cache,row,'clean',lag);
        b=case84_blind(project,cache,row,'pulse',lag);
        c=case84_blind(project,cache,row,'phase',lag);
        d=case84_blind(project,cache,row,'common',lag);
        for tag=names
            assert(isequal(b.(tag{1}),c.(tag{1}),d.(tag{1})));
        end
        nMatched=nMatched+1;
        assert(isequal(a.az,c.az) && isequal(a.s3,c.s3) && isequal(a.phi2,c.phi2));
        [aa,da]=add84_common(a);bb=add84_common(b);cc=add84_common(c);[dd,dc]=add84_common(d);
        assert(isequal(aa.common_mHz,bb.common_mHz,cc.common_mHz));
        k=find(dd.refStrobe);assert(numel(k)==47 && all(dd.commonValid(k)==1));
        assert(isequal(dd.commonT1(k),v.endpoint(2:end)));
        assert(all(k-1-dd.commonT1(k)==lag));maxLag=max(maxLag,max(k-1-dd.commonT1(k)));
        trueMean=mean(reshape(d.df0True_mHz(v.endpoint(1)+1:v.endpoint(end)),425,[]),1)';
        assert(max(abs(dc.error_mHz-(dd.common_mHz(k)-trueMean)))<1e-8);
        maxSnap=max(maxSnap,max(abs(dc.error_mHz)));
        assert(max(abs(dd.common_mHz(k)-aa.common_mHz(k)))>.4);
        % 只保留鉴频器必需输入。无参考值、驻波角、真实频差或场景标签，测量必须逐位相同。
        minimal=struct('refStrobe',d.refStrobe,'refT1',d.refT1,'df0True_mHz',d.df0True_mHz);
        ee=add84_common(minimal);
        assert(isequal(dd.common_mHz,ee.common_mHz) && isequal(dd.commonT1,ee.commonT1));
        st=add84_common(d,struct('staleFrames',425)); absent=add84_common(d,struct('missing',true));
        assert(~st.commonValid(k(1)) && all(st.commonT1(k(2:end))==dd.commonT1(k(1:end-1))));
        assert(isequal(st.common_mHz(k(2:end)),dd.common_mHz(k(1:end-1))));
        assert(~any(absent.commonValid) && all(absent.commonT1==-1));
    end
    payload=[v.data(:);v.split(:);v.df(:);v.endpoint(:);v.phases(:)];
    md=java.security.MessageDigest.getInstance('SHA-256');
    md.update(typecast(payload,'int8'));
    sha=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
    report.physical(row)=struct('row',row,'angle_deg',m.angle,'polarity',m.pol,...
        'first_mHz',m.amp,'reset_mHz',m.resetAmp,'adcSeed',m.seed(1),'phaseSeed',m.phaseSeed,...
        'sha256',sha,'first_ref_change_mHz',dd.fRef(k(13))-dd.fRef(k(12)),...
        'first_common_change_mHz',dd.common_mHz(k(13))-dd.common_mHz(k(12)));
end
% 额外种子仅用于标称鉴频器误差分布检查，不能增加物理轨迹独立样本数。
sigma=zeros(47,64);large=sigma;
for j=1:size(sigma,2)
    [~,good]=add84_common(a,struct('seed',840800+j));
    [~,bad]=add84_common(a,struct('seed',840800+j,'sigma_rad',.5e-3));
    sigma(:,j)=good.error_mHz;large(:,j)=bad.error_mHz;
end
report.sensor=da.config;
report.sensorRms_mHz=sqrt(mean(sigma(:).^2));
report.sensorMaxAbs_mHz=max(abs(sigma(:)));
report.sensorDiffRms_mHz=sqrt(mean(diff(sigma).^2,'all'));
de=abs(diff(sigma));report.diffSamples=numel(de);
report.exceed005=nnz(de>.05);report.maxAdjacentError_mHz=max(de(:));
report.noisySigma_rad=.5e-3;report.noisyRms_mHz=sqrt(mean(large(:).^2));
report.matchedReferenceTriples=nMatched;report.referenceMismatch=0;
report.maxReferenceReconstructionError_mHz=maxErr;report.maxSensorErrorInCommonCases_mHz=maxSnap;
report.maxArrivalLag=maxLag; report.clips=0; report.invalidFrames=0;
assert(report.sensorRms_mHz>.0075 && report.sensorRms_mHz<.0125);
assert(report.noisyRms_mHz>.35);
if ~isempty(dest)
    fd=fopen(dest,'w','n','UTF-8');assert(fd>=0);guard=onCleanup(@()fclose(fd)); %#ok<NASGU>
    fprintf(fd,'%s\n',jsonencode(report,'PrettyPrint',true));
end
fprintf('Verified %d equal triples, auxiliary RMS %.6f mHz.\n',nMatched,report.sensorRms_mHz);
end
