function report=timing62_native(project,folder)
% 用原生 FIR、比较器和开关扩展五电极分时复用闭环。默认 ±0.01 mrad/s 台阶，四个方向出口共用 240 ms 数值。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
here=fileparts(mfilename('fullpath'));s=jsondecode(fileread(fullfile(here,'timing62_protocol.json')));
cal=jsondecode(fileread(fullfile(here,'timing62_calibration.json')));
addpath(fullfile(project,'research','direction_status_blind_20261130'),'-end');
m='hrg_matched_direction_windows_native';assert(~bdIsLoaded(m),'请保存并关闭同名模型。');
c=timing61_physics(project,s,s.holdout.angles_deg(1),[0 8],'holdout');
dt=c.frame*c.Ts;c.windowFrames=round(s.windows_s(:)'/dt);c.dirD=cal.D(:)';c.dirZ=cal.Z;
% FIR 系数按时间从旧到新排列，块参数中翻转一次。计数上限跟随最长窗，短窗可独立恢复。
u=(0:c.windowFrames(3)-1)-(c.windowFrames(3)-1)/2;c.fit480=1000*u/(dt*(u*u'));
[c,~]=configure(c,s,5);
tmp=tempname;mkdir(tmp);file=wa82_parameters(m,tmp,struct('c',c));load_system(file);
guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
base=[m '/Three angle observations/Candidate records/Causal angular rate'];gate=[base '/Matched direction windows'];
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));save_system(m);
fixture=gateTest(gate,c);gaps=gapTest(base,c);rows={};
for k=[5 3]
    [run,meta]=configure(c,s,k);in=Simulink.SimulationInput(m);in=in.setVariable('c',run,'Workspace',m);
    o=wa82_sim(in);f=o.angleCandidates;log=o.direction62;old=o.causalScore;
    r=[old(:,[3 5]),log(:,3)];ok=logical([old(:,[4 6]),log(:,4)]);
    [v,d]=timing62_release(r,ok,c.dirD,c.dirZ);assert(isequaln(log,[v isfinite(v) r(:,3) ok(:,3) d]));
    good=all(f(:,[7 8 10])==1,2);angle=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
    [ref,ready]=timing59_rates(f(:,1),angle,good,dt,s.windows_s(:)');
    assert(isequal(ready,ok) && isequal(isfinite(r),ready));
    delta=max(abs(r(ready)-ref(ready)));assert(delta<1e-7);
    ix=o.physicalLevel;assert(isequal(ix,[run.inputLevel;run.inputLevel(end)]) && size(r,1)==s.holdout.frames);
    grid=run.rateGrid_urad_s(:);
    rows{end+1}=struct('seq',k,'beta_deg',s.holdout.angles_deg(1),'offset_16',[0 8],'family',meta.family, ...
        't',f(:,1),'physical_urad_s',grid(ix(1:end-1)),'rates',r,'numeric',log(:,1),'numeric_valid',logical(log(:,2)), ...
        'direction',log(:,5:8),'ready_bits',ok*[1;2;4],'clip_ticks',o.clipTicks,'own_angle_fit_max_delta',delta); %#ok<AGROW>
    fprintf('Native %s %d frames, max fit delta %.3g mrad/s.\n',meta.family,size(f,1),delta);
end
report=struct('revision',s.revision,'gate_cases',fixture,'gap_test',gaps,'runs',[rows{:}]);clear guard
copyfile(file,fullfile(folder,[m '.slx']));fid=fopen(fullfile(folder,'timing62_native.json'),'w','n','UTF-8');assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));
end

function [cfg,meta]=configure(cfg,s,k)
% 每次原生运行独立配置同一物理激励状态表及 ADC 两路抖动种子。
[cfg.inputLevel,meta]=timing61_schedule(s,k,cfg.rateGrid_urad_s);
cfg.p.noise_seed=meta.seeds(1);cfg.p.adc_dither_seeds=meta.seeds(2:3)';
end

function count=gateTest(g,c)
% 输入端对每个冻结的阈值检验等于与刚刚跨界，附加两个估计异号、独立质量位、无穷及空值。
D=c.dirD;Z=c.dirZ;e=16*eps(max(D));rows=[];target=[];want=[];
for b=1:2
    for w=1:2
        z=Z(w,b);delta=D(w);col=2*(b-1)+w;assert(delta>z);
        rates=[z z z;z+e z+e z+e;-z -z -z;-z-e -z-e -z-e;0 delta delta;-e delta delta];
        rows=[rows;rates];target=[target;repmat(col,6,1)];want=[want;0;1;0;-1;1;0]; %#ok<AGROW>
    end
end
testAmp=(max(Z,[],'all')+min(D))/2;assert(testAmp>max(Z,[],'all') && testAmp<min(D));
rows=[rows;0 testAmp -testAmp;repmat(.3,3,3);NaN .3 .3;.3 Inf .3;.3 .3 -Inf];count=size(rows,1);
ok=true(size(rows));for j=1:3,ok(25+j,j)=false;end
signal=zeros(count,6);signal(:,1:2:end)=rows;signal(:,2:2:end)=ok;
o=wa82_fixture('hrg_matched_gate_test',g,c,signal,(0:count-1)',1);
[v,d]=timing62_release(rows,ok,D,Z);valid480=ok(:,3)&isfinite(rows(:,3));r480=rows(:,3);r480(~valid480)=NaN;
assert(isequaln(o.direction62,[v isfinite(v) r480 valid480 d]));
assert(isequal(d(sub2ind(size(d),(1:24)',target)),want) && isequal(d(25,:),[1 -1 1 -1]));
end

function out=gapTest(base,c)
% 复制实际因果估计子系统，在已知匀速斜坡上分别撤销三种质量位，最后丢一个时间戳。
c.biasWeights=zeros(5,1);dt=c.frame*c.Ts;n=5000;clock=(0:n-1)'*dt;
t=clock+(c.validEnd+c.adcLatency)*c.Ts;bad=[1020 1980 2940];gap=3900;t(gap:end)=t(gap:end)+dt;
angle=.3e-3*t;rows=zeros(n,10);rows(:,1)=t;rows(:,9)=angle;flags=[7 8 10];rows(:,flags)=1;
for j=1:3,rows(bad(j),flags(j))=0;end
o=wa82_fixture('hrg_matched_gap_test',base,c,rows,clock,dt);log=o.direction62;old=o.causalScore;
r=[old(:,[3 5]) log(:,3)];ok=logical([old(:,[4 6]) log(:,4)]);
[ref,ready]=timing59_rates(t,angle,all(rows(:,flags)==1,2),dt,[.08 .24 .48]);
assert(isequal(ready,ok) && isequal(ready,isfinite(r)));
delta=max(abs(ref(ready)-r(ready)));assert(delta<1e-7 && max(abs(r(ready)-.3))<1e-7);
[v,d]=timing62_release(r,ready,c.dirD,c.dirZ);assert(isequaln(log,[v isfinite(v) r(:,3) ready(:,3) d]));
for j=1:3
    w=c.windowFrames(j);assert(find(ready(:,j),1)==w);
    for i=bad,assert(ready(i-1,j) && ~any(ready(i:i+w-1,j)) && ready(i+w,j));end
    assert(ready(gap-1,j) && ~any(ready(gap:gap+w-2,j)) && ready(gap+w-1,j));
end
count=nnz(isfinite(v)&~ready(:,3));assert(count==5*(816-408));
out=struct('frames',n,'window_frames',c.windowFrames,'invalid_indices1',bad,'timestamp_gap_index1',gap, ...
    'initial_ready_indices1',c.windowFrames,'invalid_recovery_indices1',bad(:)+c.windowFrames, ...
    'timestamp_recovery_indices1',gap-1+c.windowFrames,'numeric_valid_480_pending_frames',count,'max_delta_mrad_s',delta);
end
