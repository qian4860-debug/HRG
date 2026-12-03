function timing67_native(project,folder)
% 从第66号完整原生五电极模型派生观察口。以57.421875°、16位DAC零速闭环对照两条反馈。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
prior=fullfile(project,'research','dac_drive_trace_20261202');
cfg=fullfile(project,'research','zero_angle_attribution_20261201');addpath(cfg,'-end');
prot=jsondecode(fileread(fullfile(cfg,'timing65_protocol.json')));
seed=[90172651 92815657 94923709];beta=57.421875;
name='hrg_feedback_episode_native';assert(~bdIsLoaded(name),'请先关闭同名模型。');
tmp=tempname;mkdir(tmp);file=fullfile(tmp,[name '.slx']);
copyfile(fullfile(prior,'hrg_dac_drive_trace_native.slx'),file);
load_system(file);guard=onCleanup(@()close_system(name,0));
ws=get_param(name,'ModelWorkspace');old=getVariable(ws,'c');
c=timing65_setup(project,prot,beta,.05,0,seed);
z=timing65_setup(project,prot,beta,0,0,seed);
for f={'Ad','Bd','Af','As','pickoff'}
    k=f{1};c.bank.(k)=cat(3,z.(k),c.(k));
end
for f={'dirD','dirZ','phaseRef','phaseKnots','residualTable','probeFrames'}
    k=f{1};c.(k)=old.(k);
end
c.inputLevel=2*ones(prot.frames,1);c.dacStep=c.dacStep/4;c.p.dac_bits=16;
assignin(ws,'c',c);probe([name '/Amplitude and quadrature']);
set_param(name,'Description','原生五电极闭环。幅值与正交控制器内的 Feedback branch records 采集接受帧的命令；下一驱动帧生效，支路单位为 V，通道次序 Xcos、Ycos、Xsin、Ysin。');
save_system(name);
blocks=find_system(name,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(name,'SFBlockType','MATLAB Function')));
% 先用短程捕获检验帧时序、单位和下一帧实际驱动，再运行全部6800帧。
in=Simulink.SimulationInput(name);q=sim(in.setModelParameter('StopTime',num2str(10*c.frame*c.Ts,17)));
short=validateProbe(q,c);assert(size(q.feedbackBranches67,1)==10);
fprintf('Native prefix: %d active drive ticks, branch closure %.4g V.\n',short.drive_ticks,short.closure_V);
o=sim(in);r=o.feedbackBranches67;f=o.angleCandidates;st=o.direction62;basic=validateProbe(o,c);
assert(size(r,1)==6800 && all(f(:,[5:8 10])==1,'all') && ~any(o.clipTicks) && all(o.physicalLevel==2));
reference=jsondecode(fileread(fullfile(prior,'timing66_native.json')));
rec=reference.rows([reference.rows.beta_deg]==beta & [reference.rows.dac_bits]==16);
assert(isscalar(rec) && isequaln(rec.az4_rad,f(:,2:4)) && isequaln(rec.rate480_mrad_s,st(:,3)));
dt=c.Ts*c.frame;rt=o.causalScore;rates=[rt(:,[3 5]) st(:,3)];
[v,d]=timing62_release(rates,isfinite(rates),c.dirD,c.dirZ);assert(isequaln(v,st(:,1)) && isequal(d,st(:,5:8)));
assert(rec.late_false480==nnz(d(5101:6800,2)));
% 控制器在检测帧 j 产生新命令；驱动帧 j+1 接收它。归档以实际施加的零基帧对齐 MATLAB 回放。
drive0=(4785:5699)';a=r(drive0,2:5);quad=r(drive0,6:9);cmd=r(drive0,10:13);
ix=drive0+1;mask=drive0>=5601;
assert(numel(ix)==915 && nnz(mask)==99);
episode=d(ix(mask),2);
summary=struct('beta_deg',beta,'seeds',seed,'dac_bits',16,'frame_rate_Hz',1/dt, ...
    'command_order',{{'Xcos','Ycos','Xsin','Ysin'}},'ts_s',c.Ts,'total_frames',size(r,1), ...
    'diagnostic',basic,'publish_minus_capture_ticks',round((f(1,1)-r(1,1))/c.Ts), ...
    'late_false480',nnz(d(5101:6800,2)), 'event_positive_pending_negative',[nnz(episode==1) nnz(episode==0) nnz(episode==-1)],...
    'baseline_max_phase_error_rad',max(abs(rec.az4_rad-f(:,2:4)),[],1), ...
    'event_frame0_half_open',[5601 5700],'lookback_frames',816, ...
    'drive_frame0',drive0,'command_capture_t_s',r(drive0,1),'amplitude_with_feedforward_V',a, ...
    'quadrature_V',quad,'total_command_V',cmd,'observation_t_s',f(ix,1),'az4_rad',f(ix,2:4), ...
    'rate480_mrad_s',rates(ix,3),'direction480',d(ix,2),'clip_ticks',o.clipTicks);
clear guard;copyfile(file,fullfile(folder,[name '.slx']));
tmpJson=[tempname(folder) '.json'];fid=fopen(tmpJson,'w','n','UTF-8');assert(fid>=0);
writer=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(summary));clear writer
[ok,err]=movefile(tmpJson,fullfile(folder,'timing67_native.json'),'f');assert(ok,err);
fprintf('Native full trace %d frames, nominal event +/pending/-: %d/%d/%d.\n',size(r,1),summary.event_positive_pending_negative);
end

function stats=validateProbe(o,c)
% 读出原生控制器的支路、原始总命令和当前保持值；再独立驱动NCO与DAC核验下一窗实际电压。
r=o.feedbackBranches67;assert(size(r,2)==17);d=o.driveTrace66;
assert(all(abs(diff(r(:,1))-c.frame*c.Ts)<1e-13) && ~any(o.clipTicks));
total=r(:,10:13);held=r(:,14:17);
closure=max(abs(r(:,2:5)+r(:,6:9)-total),[],'all');
heldError=max(abs([c.startCommand(:)';total(1:end-1,:)]-held),[],'all');
assert(closure<1e-12 && heldError<1e-12);
% 使用第66号既有独立驱动探针，一次比对前八帧从投影系数到驱动电压、再到DAC格点。
phase=(0:c.n-1)'*c.w*c.Ts;if isfield(c,'carrierPhase_rad'),phase=phase+c.carrierPhase_rad;end
carrier=[cos(phase),sin(phase)];driveError=0;codeError=0;
for j=1:c.probeFrames
    ticks=(j-1)*c.n+(1:c.n);assert(all(round(d(ticks,1)/c.Ts)==(j-1)*c.frame+(0:c.n-1)'));
    cmd=carrier*reshape(held(j,:),2,2)';uq=min(c.dacMax,max(c.dacMin,round(cmd/c.dacStep)*c.dacStep));
    driveError=max(driveError,max(abs(cmd-d(ticks,2:3)),[],'all'));
    codeError=max(codeError,max(abs(uq-d(ticks,4:5)),[],'all'));
end
assert(driveError<1e-11 && codeError==0);
stats=struct('closure_V',closure,'held_delay_error_V',heldError,'drive_reconstruction_V',driveError, ...
    'quantized_drive_error_V',codeError,'drive_ticks',c.n*c.probeFrames,'capture_tick0',round(r(1,1)/c.Ts), ...
    'amplitude_peak_V',max(abs(r(:,2:5)),[],'all'),'quadrature_peak_V',max(abs(r(:,6:9)),[],'all'));
end

function probe(g)
% 接入原 Fc、Fs 已完成旋转的实部/虚部。只在 Accept 采集，两个原反馈通路均保持原接线。
label='Feedback branch records';p=[g '/' label];add_block('built-in/Subsystem',p);
set_param(p,'Description','按检测接受帧导出。幅值包含固有损耗前馈；支路各经 DAC 相位/占空修正矩阵。');
add_block('simulink/Sources/Digital Clock',[g '/Branch capture time'],'SampleTime','c.Ts');
inputs={'Branch capture time','Fs sine','Fs cosine','Fc cosine','Fc sine','DAC phase and duty correction','Last DAC command'};
names={'Time','Amplitude sine','Amplitude cosine','Quadrature cosine','Quadrature sine','Original total','Prior held'};
for j=1:numel(names)
    add_block('simulink/Ports & Subsystems/In1',[p '/' names{j}],'Port',num2str(j));
    add_line(g,[inputs{j} '/1'],[label '/' num2str(j)],'autorouting','on');
end
add_block('simulink/Ports & Subsystems/Enable',[p '/Enable']);wire(g,'Accept/1',[label '/Enable']);
add_block('simulink/Math Operations/Gain',[p '/Negative amplitude sine'],'Gain','-1');
wire(p,'Amplitude sine/1','Negative amplitude sine/1');
for arm={'Amplitude','Quadrature'}
    tag=arm{1};add_block('simulink/Signal Routing/Mux',[p '/' tag ' pair'],'Inputs','2');
    add_block('simulink/Math Operations/Gain',[p '/' tag ' in V'],'Gain','c.forceScale*c.drive','Multiplication','Matrix(K*u)');
    wire(p,[tag ' pair/1'],[tag ' in V/1']);
end
wire(p,'Negative amplitude sine/1','Amplitude pair/1');wire(p,'Amplitude cosine/1','Amplitude pair/2');
wire(p,'Quadrature cosine/1','Quadrature pair/1');wire(p,'Quadrature sine/1','Quadrature pair/2');
add_block('simulink/Signal Routing/Mux',[p '/Time branches actual previous'],'Inputs','5');
signals={'Time','Amplitude in V','Quadrature in V','Original total','Prior held'};
for j=1:numel(signals),wire(p,[signals{j} '/1'],['Time branches actual previous/' num2str(j)]);end
add_block('simulink/Sinks/To Workspace',[p '/Export at capture'],'VariableName','feedbackBranches67','SaveFormat','Array','MaxDataPoints','inf');
wire(p,'Time branches actual previous/1','Export at capture/1');
add_block('simulink/Sinks/Scope',[p '/Amplitude quadrature total'],'NumInputPorts','3', ...
    'Description','依次为含损耗前馈的幅值、正交、两支路总命令，每个端口四分量，单位 V。');
for j=1:3,wire(p,[signals{j+1} '/1'],['Amplitude quadrature total/' num2str(j)]);end
Simulink.BlockDiagram.arrangeSystem(p);Simulink.BlockDiagram.arrangeSystem(g);
end

function wire(p,from,to)
add_line(p,from,to,'autorouting','on');
end
