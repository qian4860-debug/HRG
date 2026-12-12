function info=verify81_native(project,includeNew)
% 磁盘模型独立编译、逐帧对拍和接口反例。每一行都跑实际 SLX。
here=fileparts(mfilename('fullpath'));
if nargin<1 || isempty(project), project=fileparts(fileparts(here)); end
if nargin<2, includeNew=true; end
m='hrg_wa81_native'; file=fullfile(here,[m '.slx']);
info=audit_wa81_strict(m,file,11,25);
info.model=m; info.release=version('-release'); info.slx_sha256=smoke81_digest(file);
info.old_slx_sha256=smoke81_digest(fullfile(project,'research','guard_joint_rtl_20261210','hrg_wa80_native.slx'));
load_system(file); done=onCleanup(@()close_system(m,0)); %#ok<NASGU>
w=load81_waveforms(project);
meas=[]; worst=zeros(1,25);
tol=zeros(1,25); tol([1 10])=1e-9; tol([3:6 21])=1e-11; tol(11:12)=1e-7;
info.tol_by_port=tol;
for row=[7 1]
    for delay=[1 0]
        c=check(sprintf('79_clean_r%d_d%d',row,delay),load81_replay(w,'79',43,row,delay));
        f=check(sprintf('79_spike_r%d_d%d',row,delay),load81_replay(w,'79',53,row,delay));
        added=nnz(f(:,24)>=3400 & c(:,22)==0 & f(:,22)~=0);
        if row==7, assert(added==0 && find(f(:,7),1)==5313+delay); end
        meas(end).extra=added;
    end
end
check('79_case143',load81_replay(w,'79',143,1,0));
check('80_physical_pulse',load81_replay(w,'b2',1,3,2));
check('80_physical_step',load81_replay(w,'b3',1,8,17));
check('80_mirror_step',load81_replay(w,'b1',10,6,0));
base=load81_replay(w,'b1',1,4,0); u=check('clean',base);
assert(find(u(:,2),1)==1453 && all(u(1:637,14)==0));
% 两次到达间任意改动裸输入。所有输出应逐位相同。
s=base; z=~s.refStrobe; s.fRef(z)=55; s.refValidIn(z)=0;
s.refSeq(z)=100; s.refT0(z)=-1; s.refT1(z)=0;
a=check('no_pulse_mutation',s); assert(isequal(a,u));
% 首个缺包右端点 5312。最后合法端点 4887，允许至 5331，5332 超时。
k=5313; s=base; s.fRef(k:end)=base.fRef(k-1);
fake=check('new_stamp_old_value',s); assert(all(fake(k:end,18)));
s.refStrobe(k:end)=0;
a=check('no_more_packets',s); assert(all(a(k:k+19,14)) && ~any(a(k+20:end,14)));
assert(a(k+20,15)==445 && all(a(k+20:end,17)==5) && all(a(k+20:end,20)));
assert(all(a(k+20:end,23)==5331) && all(a(k+20:end,21)==a(k+19,21)));
s=base; s.refStrobe(k)=0;
a=check('loss_then_reacquire',s);
assert(a(k+20,20) && ~a(end,18) && a(end,2) && a(end,23)==5331);
s=base; s.sourceStatus(k:k+9)=0;
a=check('hard_down_then_reacquire',s); assert(a(k,17)==6 && ~a(k,14) && a(k,20));
s=base; s.refStrobe(k+1)=1; s.fRef(k+1)=54;
a=check('duplicate',s); assert(a(k+1,17)==4 && a(k+1,15)==1 && ~a(k+1,16));
assert(isequal(a(:,[1:16 18:end]),u(:,[1:16 18:end])));
s=base; s.refValidIn(k)=0; s.refStrobe(k+1)=1;
a=check('invalid_then_replay',s);
assert(a(k,17)==3 && a(k+1,17)==4 && all(~a(k:k+424,14)));
s=base; idx=k+(0:5)*425;
s.refT1(idx(1))=s.refT1(idx(1))+1; s.refT0(idx(1))=s.refT0(idx(1))+1;
s.refT0(idx(2))=s.refT0(idx(2))-1;
s.refSeq(idx(3))=s.refSeq(idx(3))-1;
s.refT1(idx(4))=s.refT1(idx(4))-0.5; s.refT0(idx(4))=s.refT0(idx(4))-0.5;
s.refT1(idx(5))=s.refT1(k-1); s.refT0(idx(5))=s.refT0(k-1); s.refSeq(idx(5))=s.refSeq(k-1);
s.fRef(idx(6))=60;
a=check('bad_header_and_value',s); assert(all(a(idx(1:5),17)==4) && a(idx(6),17)==3);
assert(~any(a(idx,16)) && all(a(idx,15)>=425));
s=base; s.fRef(:)=50;
a=check('constant_frequency',s); assert(nnz(a(:,16))==47);
a=check('too_late',load81_replay(w,'b1',1,4,21)); assert(~any(a(:,16)) && ~any(a(:,14)));
s=load81_replay(w,'79',53,7,0);
for d=[2 17 20]
    a=check(sprintf('delay_%d',d),retime81(s,d*ones(47,1)));
    assert(all(a(a(:,16)==1,15)==d) && nnz(a(:,16))==47 && find(a(:,7),1)==5313+d);
end
a=check('alternating',retime81(s,mod((0:46)',2)));
assert(nnz(a(:,16))==47);
a=check('all_taps',retime81(s,mod((0:46)'*13,21)));
assert(isequal(a(a(:,16)==1,15),mod((0:46)'*13,21)));
% 将系统预置在回卷前两个序号，避免为此仿真 2700 万帧。
a=check('wrap_16bit',base,65533*425);
assert(nnz(a(:,16))==47 && isequal(a(:,[1:22 25]),u(:,[1:22 25])));
if includeNew
    for row=1:12
        q=smoke81_case(project,here,row,0);
        check(sprintf('new_pulse_%02d',row),q);
        q.cal.preferIQ=1;
        check(sprintf('iq_pulse_%02d',row),q);
    end
    q=load81_replay(w,'79',53,7,1); q.cal.preferIQ=1;
    check('iq_late_spike',q);
end
info.max_abs_by_port=worst; info.records=meas;
info.simulations=numel(meas); info.frames=sum([meas.frames]);
info.discrete_mismatch_count=0;
if includeNew, name='verify81_native.json'; else, name='verify81_history.json'; end
fid=fopen(fullfile(here,name),'w','n','UTF-8'); assert(fid>0);
out=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(info,'PrettyPrint',true));
fprintf('PASS native %d frames, %d simulations\n',info.frames,info.simulations);

    function y=check(label,sig,epoch)
        x=run81(sig);
        if nargin<3
            y=sim81_native(sig);
        else
            sig.refT0=sig.refT0+epoch; sig.refT1=sig.refT1+epoch;
            sig.refSeq=mod(sig.refSeq+epoch/425,65536);
            x(x(:,23)>=0,23)=x(x(:,23)>=0,23)+epoch; x(:,24)=x(:,24)+epoch;
            y=sim81_native(sig,epoch);
        end
        err=abs(x-y); assert(all(isfinite(err),'all'));
        [i,j]=find(err>tol,1);
        if ~isempty(i), error('%s k=%d port=%d m=%.16g slx=%.16g',label,i-1,j,x(i,j),y(i,j)); end
        worst=max(worst,max(err));
        assert(~any(y(:,14) & (y(:,15)<0 | y(:,15)>444 | y(:,7) | sig.sourceStatus~=1)));
        assert(~any(y(:,16) & (~sig.refStrobe | ~sig.refValidIn)));
        assert(all(y(:,19)==(y(:,22)~=0)) && ~any(y(:,18)&y(:,20)));
        post=(1:size(y,1))'>3400; motion=sign(sig.rateTrue);
        item=struct('case_name',label,'frames',size(y,1),'packets',nnz(y(:,16)),...
            'first_ready',first_k(y(:,2)),'first_isolation',first_k(y(:,7)),...
            'first_gap',first_k(y(:,20)),'last_angle_tick',y(end,23),...
            'post_angle_ok',nnz(post&y(:,18)),'post_not_ready',nnz(post&~y(:,2)),...
            'post_static_bad',nnz(post&sig.pol==0&y(:,19)),...
            'hit',nnz(post&motion~=0&motion==y(:,22)),...
            'reverse',nnz(post&motion~=0&motion==-y(:,22)),...
            'end_internal_urad',1e6*((y(end,5)-y(3401,5))-(sig.angleTrue(end)-sig.angleTrue(3401))),...
            'extra',[]);
        if isempty(meas), meas=item; else, meas(end+1)=item; end
        fprintf('%02d %-26s ok\n',numel(meas),label);
    end
end

function k=first_k(v)
k=find(v,1)-1; if isempty(k), k=-1; end
end
