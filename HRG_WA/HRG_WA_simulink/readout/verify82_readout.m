function info=verify82_readout(project)
% 第82号箱式窗同波形对照。基线为冻结的第81号 MATLAB。
% 425 帧为新增 MATLAB 与磁盘原生模型，仅改变参考审核窗的时段和长度归一。
% 接收事件处以原始序列直接求区间和，再作脉冲边界和 0..20 拍历史选取验证。
here=fileparts(mfilename('fullpath'));
if nargin<1 || isempty(project), project=fileparts(fileparts(here)); end
old=fullfile(project,'research','reference_event_20261212');
prior=path; resetPath=onCleanup(@()path(prior)); addpath(old);
m='hrg_wa82_readout'; file=fullfile(here,[m '.slx']);
info=audit_wa81_strict(m,file,11,27);
info.release=version('-release');
info.slug='WA82 / 408 [t1-407,t1] vs 425 [t0,t1) / 1700 Hz';
info.slx_sha256=smoke81_digest(file);
info.baseline_sha256=smoke81_digest(fullfile(old,'split81_estimate.m'));
info.physical_sha256=smoke81_digest(fullfile(old,'smoke81_pulse.bin'));
load_system(file); done=onCleanup(@()close_system(m,0));
waves=load81_waveforms(project);
records=[]; worst=struct(); nrun=0;
maxRawRes=0; maxRawSlope=0;
for row=1:12
    s=smoke81_case(project,old,row,0);
    a=trial(sprintf('pulse_%02d',row),s,true);
    b=trial(sprintf('delay20_%02d',row),retime81(s,20*ones(47,1)),false);
    assert(max(abs(a.sum425Res(logical(a.accepted))-b.sum425Res(logical(b.accepted))))<1e-12);
end
for row=[1 7]
    for delay=[0 1 20]
        c=trial(sprintf('clean_%02d_d%d',row,delay),load81_replay(waves,'79',43,row,delay),delay==1);
        f=trial(sprintf('spike_%02d_d%d',row,delay),load81_replay(waves,'79',53,row,delay),delay==1);
        post=f.rxTick>=3400;
        records(end).extra425=nnz(post & f.directionPublished~=0 & c.directionPublished==0);
        records(end).extra408=nnz(post & f.dir408~=0 & c.dir408==0);
    end
end
% 用真实有序报文覆盖全部历史抽头。不同位置脉冲有各自的二进制权重，误选一帧可区分。
s=smoke81_case(project,old,5,0); lag=mod((0:46)'*13,21);
s=retime81(s,lag); s.cal.preferIQ=1;
a=trial('all_taps',s,true);
assert(isequal(a.age(logical(a.accepted)),lag));
left=4887; right=5312;
ix=find(s.refStrobe==1 & s.refT1==right,1); assert(s.refT0(ix)==left && ix>=right+2);
for j=1:5
    ticks=[left-1 left right-1 right right+1];
    i=ticks(j)+1; s.s3(i)=s.s3(i)+2^(j-1)/1024;
end
b=trial('endpoint_pulses',s,true);
info.test_left_tick=left; info.test_right_tick=right; info.test_receive_tick=ix-1;
info.pulse_delta_expected=(2+4)/1024;
info.pulse_delta_actual=b.sum425Res(ix)-a.sum425Res(ix);
assert(abs(info.pulse_delta_actual-info.pulse_delta_expected)<1e-12);
% 只改变区间末端及之后的帧，检查相同接收帧的统计不受影响。
s.s3(right+1:ix)=s.s3(right+1:ix)+0.1;
c=trial('late_samples_only',s,true);
info.late_sample_leak=abs(c.sum425Res(ix)-b.sum425Res(ix));
assert(info.late_sample_leak<1e-12);
info.sample_period_s=1/1700; info.max_residual_oracle_error=maxRawRes;
info.max_slope_oracle_error=maxRawSlope; info.max_native_error=worst;
info.exact_discrete_mismatches=0; info.native_runs=nrun;
info.native_frames=nrun*20400; info.paired_runs=numel(records);
info.pulse=summary(records(1:2:24)); info.pulse_delay20=summary(records(2:2:24));
info.records=records;
dest=fullfile(here,'evidence'); if ~isfolder(dest), mkdir(dest); end
fout=fopen(fullfile(dest,'window82.json'),'w','n','UTF-8'); assert(fout>0);
closeOutput=onCleanup(@()fclose(fout)); fprintf(fout,'%s\n',jsonencode(info,'PrettyPrint',true));
fprintf('WA82 PASS %d paired runs, %d native frames\n',info.paired_runs,info.native_frames);
disp(jsonencode(info.pulse));

    function out=trial(label,sig,native)
        % 旧版仅在本函数被调用，同一路输入、同一标定和同一门限。
        [~,ok0,~,~,corr0,~,iso0,~,~,~,~,~,~,~,~,~,~,av0,~,~,~,dir0]=...
            split81_estimate(sig.az,sig.s3,sig.phi2,sig.fRef,sig.refValidIn,sig.rawAng,...
            sig.refStrobe,sig.refSeq,sig.refT0,sig.refT1,sig.sourceStatus,sig.cal);
        out=traces82(sig,@split82_estimate);
        if native
            z=traces82(sig,@sim82_readout); nrun=nrun+1;
            names=fieldnames(z);
            for q=1:numel(names)
                key=names{q}; v=max(abs(double(out.(key))-z.(key)));
                if ~isfield(worst,key), worst.(key)=0; end
                worst.(key)=max(worst.(key),v);
                tol=0;
                if ismember(key,{'held','predMhz'}), tol=1e-9; end
                if ismember(key,{'bias','ripple','corrAng','phiLead','anglePublished','sum425Res','sum425Slope'}), tol=1e-11; end
                if ismember(key,{'rate80','rate480'}), tol=1e-7; end
                assert(all(isfinite(z.(key))) && v<=tol,'端口 %s / %s 最大差 %.14g',label,key,v);
            end
            out=z;
        end
        % 稠密原序列在外部直接按时间戳索引，独立于 MATLAB 前缀和及 SLX 递推状态。
        tmp=sig.cal.s3; if size(tmp,1)~=5, tmp=tmp'; end
        t=sig.az; basis=[ones(size(t)) cos(t) sin(t) cos(2*t) sin(2*t)];
        diffS3=sig.s3-basis*tmp(:,2); gainS3=basis*(tmp(:,3)-tmp(:,1))/12;
        valid=logical(out.accepted);
        assert(nnz(valid)==47 && ~any(out.sum425Res(~valid)) && ~any(out.sum425Slope(~valid)));
        errSum=0; errSlope=0; avgDiff=0;
        for i=find(valid)'
            idx=sig.refT0(i)+1:sig.refT1(i); assert(numel(idx)==425 && idx(end)<i);
            e=abs(sum(diffS3(idx))-out.sum425Res(i)); errSum=max(e,errSum);
            e=abs(sum(gainS3(idx))-out.sum425Slope(i)); errSlope=max(e,errSlope);
            j=sig.refT1(i)+1; prev=j-407:j;
            avgDiff=max(avgDiff,abs(sum(diffS3(prev))/408-out.sum425Res(i)/425));
        end
        assert(errSum<1e-11 && errSlope<1e-11);
        maxRawRes=max(maxRawRes,errSum); maxRawSlope=max(maxRawSlope,errSlope);
        post=out.rxTick>=3400; moving=sig.rateTrue~=0; target=sign(sig.rateTrue);
        stat=sig.pol==0 & post; dir1=out.directionPublished;
        e0=corr0-sig.angleTrue; e1=out.corrAng-sig.angleTrue;
        rec=struct('label',label,'native425',native,'angle_deg',sig.angle,'polarity',sig.pol,...
            'mean_residual_delta_max',avgDiff,'motion',nnz(moving),'static',nnz(stat),...
            'hits408',nnz(moving&target==dir0),'hits425',nnz(moving&target==dir1),...
            'opposite408',nnz(moving&target==-dir0),'opposite425',nnz(moving&target==-dir1),...
            'bad408',nnz(stat&dir0~=0),'bad425',nnz(stat&dir1~=0),...
            'extra408',[],'extra425',[],'isolated408',nnz(post&iso0),'isolated425',nnz(post&out.refIso),...
            'ready408',nnz(post&ok0),'ready425',nnz(post&out.ready),...
            'angle408',nnz(post&av0),'angle425',nnz(post&out.angleValid),...
            'end408',double(av0(end)),'end425',double(out.angleValid(end)),...
            'end_error408_urad',1e6*(e0(end)-e0(3401)),...
            'end_error425_urad',1e6*(e1(end)-e1(3401)),...
            'iso_changed',nnz(post & iso0~=out.refIso),'direction_changed',nnz(post & dir0~=dir1));
        if isempty(records), records=rec; else, records(end+1)=rec; end
        out.dir408=dir0;
        if native, fprintf('native %-22s passed\n',label); end
    end
end

function total=summary(a)
% 只聚合完全相同的物理轨迹集合，不将移时副本当独立波形。
names={'motion','static','hits408','hits425','opposite408','opposite425','bad408','bad425',...
    'isolated408','isolated425','ready408','ready425','angle408','angle425',...
    'end408','end425','iso_changed','direction_changed'};
for k=1:numel(names)
    key=names{k}; total.(key)=sum([a.(key)]);
end
end
