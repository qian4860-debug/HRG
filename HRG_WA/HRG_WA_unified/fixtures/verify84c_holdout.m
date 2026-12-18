function r=verify84c_holdout(project,cache,dest)
% 84C 机电轨、时序和同报文核验。仅校核物理与回放函数，不加载待评算法。
[p,digest]=protocol84c_holdout();
if nargin<3,dest=fullfile(fileparts(mfilename('fullpath')),'holdout84c_evidence.json');end
fields={'refStrobe','refSeq','refT0','refT1','refValidIn','sourceStatus','fRef'};
legal=[fields {'az','s3','phi2','rawAng','common_mHz','commonT1','commonValid','cal'}];
r=struct('release',version('-release'),'protocolSHA256',digest,'physical',36,'familyRows',12,...
    'framesPerRun',20400,'repeats',3,'matched',0,'referenceFields',{fields},'ports',{legal},...
    'clips',0,'invalid',0,'referenceDifferences',0,'maxRefError_mHz',0,'maxCommonError_mHz',0,...
    'maxPhaseError_rad',0,'lagHistogram',zeros(1,21));
r.digestOrder='SHA256 little endian binary64 column major: data, split, df, endpoint, phases';
% 协议中的 kernelSHA256 是旧登记值，保留原始协议，不据此证明两个内核相同。
% 直接逐字比较从 build_kernel_df0 到文件末尾的全部局部函数，并单列实际摘要。
src=fullfile(project,'HRG_WA_unified',p.kernelAncestor);
ancestor=strrep(fileread(src),sprintf('\r\n'),newline);
generator=strrep(fileread(which('generate84c_holdout')),sprintf('\r\n'),newline);
marker='function [K,cf]=build_kernel_df0(';
ix=strfind(ancestor,marker);iy=strfind(generator,marker);
assert(isscalar(ix) && isscalar(iy) && strcmp(ancestor(ix:end),generator(iy:end)));
r.source=struct('protocolField',p.kernelSHA256,'ancestorSHA256',hash(ancestor),...
    'generatorSHA256',hash(generator),'sharedCodeSHA256',hash(ancestor(ix:end)),...
    'fieldMatchesFile',strcmp(hash(ancestor),p.kernelSHA256),'sharedCodeEqual',true);
ep=(212:425:20399)';tick=(0:20399)';n=p.frames;
for row=1:12
    d=load(fullfile(cache,sprintf('holdout84c_%02d.mat',row)));m=d.m;
    group=ceil(row/3);
    assert(strcmp(m.protocol,digest) && m.stateCount==26 && m.fs==1700 && m.period==425);
    assert(isequal(d.endpoint,ep) && isequal(size(d.data),[20400 3 3]) && all(isfinite(d.data),'all'));
    assert(m.row==row && m.angle==p.angles_deg(group) && m.pol==p.polarity(mod(row-1,3)+1));
    assert(m.seed(1)==p.adcSeed+row*p.skip && all(m.valid==n) && ~any(m.clips,'all'));
    first=p.start(row,1);
    assert(isequal(d.data(1:first,:,1),d.data(1:first,:,2),d.data(1:first,:,3)));
    pulse=zeros(size(tick));
    for j=1:4
        k=p.start(row,j)+(1:p.width(row,j));pulse(k)=p.amplitude_mHz(row,j);
        assert(~isequal(d.data(k,:,1),d.data(k,:,2)) && ~isequal(d.data(k,:,1),d.data(k,:,3)));
    end
    cm=.5*(-1)^group*pulse;
    assert(isequal(d.split,50+[0*tick pulse 0*tick]) && isequal(d.df,200+[0*tick 0*tick cm]));
    % 以物理分裂积分和区间样点均值分别验证相位及报文。保持槽宽随延迟变化。
    ph=cumsum(d.split(:,1:2),1);err=max(abs(ph(ep,:)*2*pi/(1000*1700)-d.phases(:,1:2)),[],'all');
    assert(err<1e-12 && isequal(d.phases(:,2),d.phases(:,3)));
    r.maxPhaseError_rad=max(r.maxPhaseError_rad,err);
    bins=mean(reshape(pulse(ep(1)+1:ep(end)),425,[]),1)';
    common=mean(reshape(cm(ep(1)+1:ep(end)),425,[]),1)';
    edge=diff([false;bins~=0;false]);front=find(edge==1);back=find(edge==-1);
    assert(numel(front)==4 && nnz(bins)==5 && isequal(back-front,[1;2;1;1]));
    left=find(bins~=0);mid=left(3);assert(mid==front(2)+1);
    for rep=1:3
        [a,clean]=case84c_holdout(project,cache,row,'clean',rep);
        [b,body]=case84c_holdout(project,cache,row,'pulse',rep);
        [c,phase]=case84c_holdout(project,cache,row,'phase',rep);
        [e,aux]=case84c_holdout(project,cache,row,'common',rep);
        for v={a,b,c,e},assert(isequal(sort(fieldnames(v{1})),sort(legal(:))));end
        for f=fields,assert(isequal(b.(f{1}),c.(f{1}),e.(f{1})));end
        assert(isequal(a.az,c.az) && isequal(a.phi2,c.phi2) && isequal(a.s3,c.s3));
        assert(isequal(a.common_mHz,b.common_mHz,c.common_mHz));
        assert(isequal(clean.relative,body.relative,phase.relative,aux.relative));
        offset=row*p.skip+rep;
        rs=RandStream('mt19937ar','Seed',p.noiseSeed+offset);
        noise=p.referencePhaseSigma_urad(rep)*1e-6*randn(rs,numel(ep),1);
        nominal=50+diff(noise)*(1700*1000/(2*pi*425));
        arrival=find(b.refStrobe);lag=arrival-1-ep(2:end);span=[diff(arrival);n+1-arrival(end)];
        assert(numel(arrival)==47 && all(lag>=0 & lag<=20) && isequal(arrival,find(a.refStrobe)));
        assert(isequal(b.refSeq(arrival),(1:47)') && isequal(b.refT0(arrival),ep(1:end-1)));
        assert(isequal(b.refT1(arrival),ep(2:end)) && all(b.refValidIn==1) && all(b.sourceStatus==1));
        assert(isequal(e.commonT1(arrival),ep(2:end)) && all(e.commonValid(arrival)));
        assert(isequal(body.front,phase.front,aux.front,arrival(front)) && ...
            isequal(body.back,phase.back,aux.back,arrival(back)) && body.middle==arrival(mid));
        initial=50*ones(arrival(1)-1,1);
        err=max([abs(b.fRef-[initial;repelem(nominal+bins,span)]);...
            abs(a.fRef-[initial;repelem(nominal,span)])]);
        assert(err<1e-9);r.maxRefError_mHz=max(r.maxRefError_mHz,err);
        r.maxCommonError_mHz=max(r.maxCommonError_mHz,max(abs(e.common_mHz(arrival)-200-common)));
        r.matched=r.matched+1;r.lagHistogram=r.lagHistogram+histcounts(lag,-.5:1:20.5);
    end
    md=java.security.MessageDigest.getInstance('SHA-256');
    md.update(typecast([d.data(:);d.split(:);d.df(:);d.endpoint(:);d.phases(:)],'uint8'));
    sha=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
    r.row(row)=struct('row',row,'angle_deg',m.angle,'polarity',m.pol,'adcSeed',m.seed(1),...
        'idealBins_mHz',bins(left),'idealFrontDelta_mHz',bins(front),'idealReturnDelta_mHz',-bins(back-1),...
        'idealMiddleDelta_mHz',bins(mid)-bins(mid-1),'sha256',sha);
end
assert(all(r.lagHistogram>0) && sum(r.lagHistogram)==36*47 && r.matched==36);
if ~isempty(dest)
    fd=fopen(dest,'w','n','UTF-8');assert(fd>=0);guard=onCleanup(@()fclose(fd));
    fprintf(fd,'%s\n',jsonencode(r,'PrettyPrint',true));
end
fprintf('Matched %d x 3 arms, residual %.4g mHz.\n',r.matched,r.maxRefError_mHz);
end

function text=hash(src)
md=java.security.MessageDigest.getInstance('SHA-256');
md.update(unicode2native(src,'UTF-8'));
text=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
end
