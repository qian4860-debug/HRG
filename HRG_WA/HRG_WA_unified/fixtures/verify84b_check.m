function report=verify84b_check(project,cache,dest)
% 第84号第二阶段，逐帧核查新机电轨迹、短脉冲时标及三臂全等报文。无分类器参与。
% 每个统计使用独立的整数帧地址，导出的参考右端点均为零基。相位噪声在各臂间复用。
here=fileparts(mfilename('fullpath'));
if nargin<1||isempty(project),project=fileparts(fileparts(here));end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA84b_check');end
if nargin<3,dest=fullfile(here,'check84b_evidence.json');end
old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
addpath(fullfile(project,'HRG_WA_unified','fixtures'));
t=(0:20399)'; ep=(212:425:20399)';
starts=[4566 12883 17811];widths=[158 158 80];
points=[4887 5312 12962 13812 18062 18487 13387]';
angles=[10.6 55.6 19.125 60];pols=[0 1 -1];fs=1700;
fields={'refStrobe','refSeq','refT0','refT1','refValidIn','sourceStatus','fRef'};
report=struct('version',version('-release'),'experiment','84b_check','physicalRuns',36,...
    'framesPerRun',numel(t),'familyRows',12,'delays',[0 20],'fs_Hz',fs,...
    'widths',widths,'starts',starts,'endsExclusive',starts+widths,'sweepMeanOverlapFrames',[158 79 79 80],...
    'edgeT1',points(1:6),'equalInteriorT1',points(7),'referenceFields',{fields},...
    'scope','Synthetic 26-state TDM closed loop. Independent checks on waveform structure and packet reconstruction.',...
    'digestOrder','SHA256 of concatenated little-endian binary64 column-major data, split, df, endpoint, phases');
nCompare=0;peakFreq=0;peakPhase=0;peakCM=0;peakSlope=0;peakJump=0;
for row=1:12
    d=load(fullfile(cache,sprintf('blind84_%02d.mat',row)));m=d.m;
    group=ceil(row/3);sgn=(-1)^(row+1);amps=sgn*[1.25 -1.25 1.50];
    assert(isequal([m.amp m.resetAmp m.shortAmp],amps));
    assert(isequal([m.startTick m.resetTick m.shortTick],starts));
    assert(isequal([m.firstWidth m.resetWidth m.shortWidth],widths));
    assert(m.seed(1)==897001+100*row && m.phaseSeed==m.seed(1)+98);
    assert(m.stateCount==26 && m.frames==20400 && m.period==425 && m.fs==fs);
    assert(m.angle==angles(group) && m.pol==pols(mod(row-1,3)+1));
    assert(isequal(d.endpoint,ep) && isequal(size(d.data),[20400 3 3]));
    assert(all(isfinite(d.data),'all') && ~any(m.clips,'all') && all(m.valid==20400));
    assert(isequal(d.data(1:starts(1),:,1),d.data(1:starts(1),:,2),d.data(1:starts(1),:,3)));
    % 独立按三段支持集重建本体和共模频率，均不取参考报文的反推结果。
    pulse=zeros(size(t));
    for j=1:3,pulse(starts(j)+(1:widths(j)))=amps(j);end
    cm=.5*(-1)^group*pulse;
    assert(isequal(d.split,50+[0*t pulse 0*t]) && isequal(d.df,200+[0*t 0*t cm]));
    for j=1:3
        k=starts(j)+(1:widths(j));
        assert(~isequal(d.data(k,:,1),d.data(k,:,2)) && ~isequal(d.data(k,:,1),d.data(k,:,3)));
    end
    % 先从物理频率积分重建每个端点相位，再从各区间的样点均值重建参考报文。
    stream=RandStream('mt19937ar','Seed',m.phaseSeed);noise=30e-6*randn(stream,numel(ep),1);
    v=[zeros(1,2);cumsum(d.split(:,1:2))];ph=v(ep+1,:)*(2*pi/(1000*fs))+noise;
    phError=max(abs(d.phases(:,1:2)-ph),[],'all');
    assert(phError<1e-12 && isequal(d.phases(:,2),d.phases(:,3)));
    peakPhase=max(peakPhase,phError);
    ideal=mean(reshape(pulse(ep(1)+1:ep(end)),425,[]),1)';
    [hit,idx]=ismember(points,ep(2:end));assert(all(hit) && nnz(ideal)==4);
    delta=ideal(idx)-ideal(idx-1);
    known=sgn*[197.5;-197.5;-98.75;98.75;120;-120;0]/425;
    assert(max(abs(delta-known))<1e-12);
    clean=50+diff(noise)*fs*1000/(2*pi*425);
    measured=clean+ideal;
    cmMean=200+mean(reshape(cm(ep(1)+1:ep(end)),425,[]),1)';
    seed=897061+100*row;
    for lag=report.delays
        a=case84_blind(project,cache,row,'clean',lag);
        b=case84_blind(project,cache,row,'pulse',lag);
        c=case84_blind(project,cache,row,'phase',lag);
        e=case84_blind(project,cache,row,'common',lag);
        for key=fields,assert(isequal(b.(key{1}),c.(key{1}),e.(key{1})));end
        arrival=find(b.refStrobe);assert(isequal(arrival,ep(2:end)+lag+1));
        assert(isequal(b.refSeq(arrival),(1:47)') && isequal(b.refT0(arrival),ep(1:end-1)) && ...
            isequal(b.refT1(arrival),ep(2:end)) && all(b.refValidIn==1) && all(b.sourceStatus==1));
        expected=50+0*t;expectedClean=expected;
        for j=1:numel(arrival)
            win=arrival(j):min(numel(t),arrival(j)+424);
            expected(win)=measured(j);expectedClean(win)=clean(j);
        end
        err=max([abs(b.fRef-expected);abs(a.fRef-expectedClean)]);
        assert(err<1e-9);peakFreq=max(peakFreq,err);nCompare=nCompare+1;
        assert(isequal(a.az,c.az) && isequal(a.phi2,c.phi2) && isequal(a.s3,c.s3));
        assert(isequal(a.splitTrue_mHz,c.splitTrue_mHz,e.splitTrue_mHz,50+0*t));
        assert(isequal(a.df0True_mHz,b.df0True_mHz,c.df0True_mHz,200+0*t));
        assert(isequal(b.splitTrue_mHz,50+pulse) && isequal(e.df0True_mHz,200+cm));
        assert(isequal(a.angleTrue,b.angleTrue,c.angleTrue,e.angleTrue));
        cfg=struct('seed',seed); aa=add84_common(a,cfg);bb=add84_common(b,cfg);
        cc=add84_common(c,cfg);ee=add84_common(e,cfg);
        assert(isequal(aa.common_mHz,bb.common_mHz,cc.common_mHz));
        assert(isequal(ee.commonT1(arrival),ep(2:end)) && all(ee.commonValid(arrival)));
        cmError=ee.common_mHz(arrival)-cmMean;
        peakCM=max(peakCM,max(abs(cmError)));peakSlope=max(peakSlope,max(abs(diff(cmError))));
        jumps=b.fRef(arrival(idx))-b.fRef(arrival(idx-1));peakJump=max(peakJump,max(abs(jumps)));
    end
    md=java.security.MessageDigest.getInstance('SHA-256');
    md.update(typecast([d.data(:);d.split(:);d.df(:);d.endpoint(:);d.phases(:)],'uint8'));
    sha=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
    report.rows(row)=struct('row',row,'angle_deg',m.angle,'polarity',m.pol,'amp_mHz',amps,...
        'adcSeed',m.seed(1),'refSeed',m.phaseSeed,'commonSeed',seed,'sha256',sha,...
        'idealDelta_mHz',delta,'measuredDelta_mHz',jumps);
end
report.matchedTriples=nCompare; report.comparedFrames=nCompare*numel(t);
report.clips=0;report.invalidFrames=0;report.referenceMismatch=0;
report.maxPhaseError_rad=peakPhase;report.maxReferenceError_mHz=peakFreq;
report.maxAbsMeasuredJump_mHz=peakJump;report.maxCommonError_mHz=peakCM;
report.maxCommonDifferenceError_mHz=peakSlope;
if ~isempty(dest)
    fd=fopen(dest,'w','n','UTF-8');assert(fd>=0);closeFile=onCleanup(@()fclose(fd)); %#ok<NASGU>
    fprintf(fd,'%s\n',jsonencode(report,'PrettyPrint',true));
end
fprintf('Verified %d matched triples, max packet residual %.3g mHz.\n',nCompare,peakFreq);
end
