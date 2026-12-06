function timing69_native(project,folder)
% 第69号：把第68号带通整形元件接入第67号原生整机的真实反馈路径。
% 模型默认回放种子1、57.421875度、静止。系数按移位近似取值，残差运算仍为双精度。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
research=fullfile(project,'research');
addpath(fullfile(research,'bp_nsd_drive_20261203'),fullfile(research,'matched_direction_windows_20261130'),'-end');
name='hrg_budget69_native';source='hrg_bp_nsd_native';
assert(~bdIsLoaded(name) && ~bdIsLoaded(source),'请关闭两个同名模型。');
work=tempname;mkdir(work);file=fullfile(work,[name '.slx']);
copyfile(fullfile(research,'feedback_episode_replay_20261202','hrg_feedback_episode_native.slx'),file);
load_system(file);guard=onCleanup(@()close_system(name,0));
load_system(fullfile(research,'bp_nsd_drive_20261203',[source '.slx']));
refGuard=onCleanup(@()close_system(source,0));
ws=get_param(name,'ModelWorkspace');c=getVariable(ws,'c');
% 第1至3组按预设规则选出的工作点。独立检查程序再与留出批次的实际设置逐项比对。
u=40;d=0;
c.dacStep=2^-12;c.p.dac_bits=12;c.p.adc_noise_rms=u/1e6;c.p.adc_dither_lsb_rms=d;
assert(c.p.noise_seed==90172651 && c.frame==3200 && c.n==800 && c.probeFrames==8);
assignin(ws,'c',c);assignin(ws,'alpha',2-2^-14-2^-20);
insert_shape([name '/Converters'],source);clear refGuard
set_param(name,'Description','分时五电极整机。Converters 内为双轴12位跨窗误差反馈，驱动前八帧的命令、电压和误差在 Drive monitor 观察。');
save_system(name);clear guard
load_system(file);guard=onCleanup(@()close_system(name,0));
blocks=find_system(name,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(name,'SFBlockType','MATLAB Function')));
% 冷启动后直接取真实闭环每一拍的未量化命令，逐帧用独立MATLAB路径核对12位输出。
in=Simulink.SimulationInput(name);
short=sim(in.setModelParameter('StopTime',num2str(10*c.frame*c.Ts,17)));
verify_drive(short.driveTrace66,c);fprintf('Native eight-frame DAC prefix passed.\n');
o=sim(in);f=o.angleCandidates;st=o.direction62;drive=o.driveTrace66;
verify_drive(drive,c);assert(isequal(drive,short.driveTrace66));
assert(size(f,1)==6800 && all(f(:,[5:8 10])==1,'all') && ~any(o.clipTicks) && all(o.physicalLevel==2));
rates=[o.causalScore(:,[3 5]) st(:,3)];
[~,direction]=timing62_release(rates,isfinite(rates),c.dirD,c.dirZ);
assert(isequal(direction,st(:,5:8)));
v=direction(5101:6800,2);
result=struct('beta',57.421875,'noise_uV',u,'dither',d,'truth',0,'dac',12, ...
    'frames',size(f,1),'prefix_drive_ticks',size(drive,1),'code_mismatches',0, ...
    'clip_ticks',o.clipTicks,'late_counts',[nnz(v<0) nnz(v==0) nnz(v>0)], ...
    'phase_rad',f(:,4),'direction',direction(:,2),'rate480',rates(816:end,3));
clear guard
copyfile(file,fullfile(folder,[name '.slx']));
tmp=tempname(folder);fid=fopen(tmp,'w','n','UTF-8');assert(fid>=0);writer=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(result));clear writer
[ok,msg]=movefile(tmp,fullfile(folder,'timing69_native.json'),'f');assert(ok,msg);
fprintf('Native result %g uV, %.1f LSB: %d late false frames.\n',u,d,nnz(v));
end

function insert_shape(g,source)
% 保持原电压到码值换算、物理驱动门和THX2024检测链。仅以原生整形子系统替换静态舍入。
delete_line(g,'DAC quantizer to codes/1','DAC quantizer/1');
delete_line(g,'DAC quantizer/1','DAC quantizer volts/1');delete_block([g '/DAC quantizer']);
sub=[g '/Gated EF12'];
add_block('built-in/Subsystem',sub,'Position',[1460 306 1540 364], ...
    'Description','第一口为双轴命令，单位 LSB。第二口为驱动使能。关断时两级误差寄存器分别自保持。');
add_block('built-in/Inport',[sub '/Command LSB'],'Position',[228 205 258 219]);
add_block('built-in/Inport',[sub '/Drive'],'Position',[225 345 255 359],'Port','2');
add_block('built-in/Outport',[sub '/Output code'],'Position',[910 202 940 216]);
for label={'Add feedback','Internal w','Round code','Signed 12 bit','Residual','Hold 1','Hold 2','Error z1','Error z2','Coefficient'}
    block=label{1};add_block([source '/' block],[sub '/' block]);
end
for i=1:2
    sw=sprintf('Hold %d',i);delay=sprintf('Error z%d',i);
    set_param([sub '/' delay],'SampleTime','c.Ts');set_param([sub '/' sw],'Criteria','u2 ~= 0');
    wire(sub,'Drive/1',[sw '/2']);wire(sub,[sw '/1'],[delay '/1']);wire(sub,[delay '/1'],[sw '/3']);
end
wire(sub,'Command LSB/1','Add feedback/1');wire(sub,'Coefficient/1','Add feedback/2');
wire(sub,'Add feedback/1','Internal w/1');wire(sub,'Error z2/1','Internal w/2');
wire(sub,'Internal w/1','Round code/1');wire(sub,'Round code/1','Signed 12 bit/1');
wire(sub,'Internal w/1','Residual/1');wire(sub,'Signed 12 bit/1','Residual/2');
wire(sub,'Residual/1','Hold 1/1');wire(sub,'Error z1/1','Hold 2/1');
wire(sub,'Error z1/1','Coefficient/1');wire(sub,'Signed 12 bit/1','Output code/1');
wire(g,'DAC quantizer to codes/1','Gated EF12/1');wire(g,'Drive/1','Gated EF12/2');
wire(g,'Gated EF12/1','DAC quantizer volts/1');
end

function wire(g,a,b)
add_line(g,a,b,'autorouting','on');
end

function verify_drive(d,c)
% 对拍输入取自原生模型，隔离机电积分误差。八个有效窗之间不重置残差。
slots=(0:c.n-1)'+(0:c.probeFrames-1)*c.frame;
assert(isequal(round(d(:,1)/c.Ts),slots(:)));
phase=(0:c.n-1)'*c.Ts*c.w;
arm=struct('step',c.dacStep,'low_code',-2048,'high_code',2047,'shape',true, ...
    'dither',false,'coefficient',2-2^-14-2^-20,'project',(2/c.n)*[cos(phase) sin(phase)]');
state=[];
for j=1:c.probeFrames
    ix=(j-1)*c.n+(1:c.n);[u,state]=timing68_quantize(d(ix,2:3),state,arm);
    assert(isequal(u,d(ix,4:5)) && state.clipped_samples==0);
end
end
