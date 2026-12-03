function verify_timing68_quantize(project,folder)
% 对第68号有符号 DAC 进行局部验证。硬件时隙由两帧真实回调核对，量化器另用逐拍参考复算。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
spec=jsondecode(fileread(fullfile(folder,'timing68_protocol.json')));
n=spec.drive_ticks;off=spec.frame_ticks-n;fs=spec.physical_clock_Hz;
assert(n==800 && off==2400 && abs(fs/n-spec.carrier_Hz)<1e-9);
t=(0:n-1)'*(2*pi/n);step=2^-12;
% 与扫描使用同样的16位最大长度序列，单独核验全周期、符号计数和两个起始位置。
pattern=prbs();seeds=spec.seed_rows(1,:);
base=struct('step',step,'low_code',-2048,'high_code',2047,'shape',true,'dither',false, ...
    'pattern',pattern,'offsets',mod(seeds(1:2),numel(pattern)),'project',2/n*[cos(t) sin(t)]');
assert(diff(base.offsets)~=0);
raw=step*[127.31*cos(t+.23),-93.71*sin(t+.61);-211.47*sin(t+.58),67.57*cos(t+.43)];
% 第一窗收尾增加已知非整数码阶跃。纯正弦在精确系数下有时会在三个整周期后回到原状态，
% 此时即使错误地用零推进关断窗，第二窗也可能同码，无法区分冻结和误推进。
raw(n,:)=raw(n,:)+step*[.271 -.183];
coeff=[2*cos(2*pi*spec.carrier_Hz/fs),2-2^-14-2^-20];
rows={};notches={};m=0;
for k=1:2
    p=base;p.coefficient=coeff(k);
    % 在末两拍送入1/8 LSB和0，均在舍入死区。从实际状态比值反推系数及双边零点。
    pulse=zeros(n,2);pulse(end-1,:)=step*[.125 -.125];
    [u,s]=timing68_quantize(pulse,[],p);assert(~any(u,'all'));
    measured=s.z1./s.z2;assert(max(abs(measured-coeff(k)))<1e-14);
    f0=fs*acos(measured(1)/2)/(2*pi);
    z=exp(-2i*pi*spec.carrier_Hz/fs);response=abs(1-measured(1)*z+z^2);
    notches{k}=struct('coefficient',measured(1),'active_tick_notch_Hz',f0, ...
        'offset_from_carrier_Hz',f0-spec.carrier_Hz,'residual_transfer_at_carrier',response); %#ok<AGROW>
    for d=[false true]
        p.dither=d;m=m+1;rows{m}=check_two_frames(raw,p,off); %#ok<AGROW>
    end
end
assert(abs(notches{1}.offset_from_carrier_Hz)<1e-6);
assert(abs(notches{2}.offset_from_carrier_Hz)>1 && abs(notches{2}.offset_from_carrier_Hz)<50);
% 空窗不进入量化器。用主帧核的两帧原始驱动电压重新调用，核对实际时隙、码值、PRBS索引。
addpath(fullfile(project,'research','zero_angle_attribution_20261201'),'-end');
prior=jsondecode(fileread(fullfile(project,'research','zero_angle_attribution_20261201','timing65_protocol.json')));
prior.frames=2;[c,K]=timing65_setup(project,prior,spec.archived_angles_deg(1),spec.split_Hz,0,seeds);
c.dacStep=step;c.p.dac_bits=12;stream=adc55_stream(c);
assert(c.n==n && c.frame==spec.frame_ticks && c.driveEnd==n && abs(c.Ts*fs-1)<1e-14);
[~,st,codes]=adc55_fast_run(c,K,stream,true,ones(2,1),true,@(v,h)timing68_quantize(v,h,p));
[one,state]=timing68_quantize(codes.dac_input_V(1:n,:),[],p);
[two,state]=timing68_quantize(codes.dac_input_V(n+1:end,:),state,p);
assert(isequal([one;two]/step,codes.dac) && isequal(st.drive_quantizer,state));
assert(state.position==2*n && state.frames==2 && ~state.clipped_samples);
% 用电压轨两端的半码和整码验证正负饱和；从零反馈出发仅在末拍越轨，隔离饱和记忆影响。
test=zeros(n,2);test(end,:)=step*[-2048.5 2047.5];p.dither=false;
for mode=[true false]
    p.shape=mode;[clip,sc]=timing68_quantize(test,[],p);
    assert(isequal(clip(end,:)/step,[-2048 2047]) && sc.clipped_samples==2);
    if mode,assert(isequal(sc.z1,[-.5 .5]));end
end
half=zeros(n,2);half(1:2,:)=step*[.5 -.5;-2048 2047];
[ties,st]=timing68_quantize(half,[],p);
assert(isequal(ties(1:2,:)/step,[1 -1;-2048 2047]) && st.clipped_samples==0);
% 无反馈抖动臂同样用实际PRBS逐拍比对，覆盖零输入恰在正、负半码的启动条件。
p.dither=true;[ud,sd]=timing68_quantize(zeros(n,2),[],p);
assert(isequal(ud/step,pattern(mod((0:n-1)'+p.offsets,numel(pattern))+1)) && sd.position==n);
summary=struct('notches',[notches{:}],'cases',[rows{:}],'prbs_period',numel(pattern), ...
    'drive_slots_frame0_inclusive',[0 n-1],'held_ticks_per_frame',off,'callback_active_ticks',state.position, ...
    'clipped_axis_samples',sc.clipped_samples,'tie_codes',ties(1,:)/step,'rail_codes',clip(end,:)/step, ...
    'zero_input_dither_first_codes',ud(1,:)/step,'callback_code_match',true);
tmp=[tempname(folder) '.json'];fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(summary));clear guard
[ok,msg]=movefile(tmp,fullfile(folder,'timing68_quantizer_check.json'),'f');assert(ok,msg);
fprintf('Two-frame callback, four EF arms and endpoint tests passed. Active-tick notch %.6f / %.6f Hz.\n', ...
    notches{1}.active_tick_notch_Hz,notches{2}.active_tick_notch_Hz);
end

function r=check_two_frames(raw,p,off)
% 误差状态 e=w-q 不含本拍抖动，故 q-v=-e+a*e[-1]-e[-2]。独立按时间先后计算双轴。
n=size(raw,1)/2;v=raw/p.step;
[u1,s1]=timing68_quantize(raw(1:n,:),[],p);[u2,s2]=timing68_quantize(raw(n+1:end,:),s1,p);
code=[u1;u2]/p.step;expected=zeros(2*n,2);e=zeros(2*n+2,2);
for j=1:2*n
    w=v(j,:)+p.coefficient*e(j+1,:)-e(j,:);
    if p.dither
        index=1+mod(j-1+p.offsets,numel(p.pattern));d=.5*reshape(p.pattern(index),1,2);
    else
        d=[0 0];
    end
    b=w+d;expected(j,:)=sign(b).*floor(abs(b)+.5);e(j+2,:)=w-expected(j,:);
end
assert(isequal(expected,code) && ~s2.clipped_samples && s2.position==2*n*double(p.dither));
assert(isequal(s2.z1,e(end,:)) && isequal(s2.z2,e(end-1,:)));
residual=code-v+e(3:end,:)-p.coefficient*e(2:end-1,:)+e(1:end-2,:);
assert(max(abs(residual),[],'all')<1e-12 && s2.peak_error_state_LSB<=.5+.5*p.dither+1e-13);
err=[u1;u2]-raw;proj=[p.project*err(1:n,:);p.project*err(n+1:end,:)];
assert(abs(sum(err.^2,'all')-s2.sample_sum_sq_V2)<1e-15);
assert(abs(sum(proj.^2,'all')-s2.carrier_sum_sq_V2)<1e-15);
assert(max(abs(proj(1:2,:)+proj(3:4,:)-s2.carrier_sum_V),[],'all')<1e-14);
% 连续送入1600个有效拍应与两帧之间冻结完全一致。对照分别只清误差寄存器及误推进关断拍。
wide=p;wide.project=[p.project p.project]/2;
[allDrive,cont]=timing68_quantize(raw,[],wide);
assert(isequal(allDrive,[u1;u2]) && isequal(s2.z1,cont.z1) && isequal(s2.z2,cont.z2) && s2.position==cont.position);
reset=s1;reset.z1=[0 0];reset.z2=[0 0];
badReset=timing68_quantize(raw(n+1:end,:),reset,p);
gap=p;gap.project=zeros(2,off);[~,advanced]=timing68_quantize(zeros(off,2),s1,gap);
badAdvance=timing68_quantize(raw(n+1:end,:),advanced,p);
assert(nnz(u2~=badReset)>0 && nnz(u2~=badAdvance)>0, ...
    '非整数阶跃未区分复位或误推进。a=%.17g，dither=%d，码差=%d/%d。',p.coefficient,p.dither,nnz(u2~=badReset),nnz(u2~=badAdvance));
r=struct('coefficient',p.coefficient,'dither',p.dither,'reference_code_differences',nnz(code~=expected), ...
    'reset_changed_axis_samples',nnz(u2~=badReset),'advanced_gap_changed_axis_samples',nnz(u2~=badAdvance), ...
    'max_residual_LSB',max(abs(residual),[],'all'),'peak_state_LSB',s2.peak_error_state_LSB, ...
    'continuous_vs_frozen_differences',nnz(allDrive~=[u1;u2]));
end

function pattern=prbs()
% 以最低位输出，Galois 16 位反馈掩码 0xB400。以位移多项式生成，检查无零态及完整周期。
pattern=zeros(65535,1);seen=false(65535,1);x=1;
for j=1:65535
    assert(x>0 && ~seen(x));seen(x)=true;bit=mod(x,2);pattern(j)=2*bit-1;
    x=bitxor(floor(x/2),bit*46080);
end
assert(x==1 && nnz(pattern>0)==32768);
end
