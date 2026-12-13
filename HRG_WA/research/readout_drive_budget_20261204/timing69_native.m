function timing69_native(project,folder)
% 第69号：把第68号带通整形元件接入第67号原生整机的真实反馈路径。
% 模型默认回放种子1、57.421875度、静止。系数按移位近似取值，残差运算仍为双精度。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
research=fullfile(project,'research');
addpath(fullfile(research,'bp_nsd_drive_20261203'),fullfile(research,'matched_direction_windows_20261130'),'-end');
name='hrg_budget69_native';source='hrg_bp_nsd_native';
assert(~bdIsLoaded(name) && ~bdIsLoaded(source),'请关闭两个同名模型。');
work=tempname;mkdir(work);file=wa82_parameters(name,work);
load_system(file);guard=onCleanup(@()close_system(name,0));
ws=get_param(name,'ModelWorkspace');c=getVariable(ws,'c');
% 第1至3组按预设规则选出的工作点。独立检查程序再与留出批次的实际设置逐项比对。
u=40;d=0;
c.dacStep=2^-12;c.p.dac_bits=12;c.p.adc_noise_rms=u/1e6;c.p.adc_dither_lsb_rms=d;
assert(c.p.noise_seed==90172651 && c.frame==3200 && c.n==800 && c.probeFrames==8);
assignin(ws,'c',c);assignin(ws,'alpha',2-2^-14-2^-20);
save_system(name);clear guard
load_system(file);guard=onCleanup(@()close_system(name,0));
blocks=find_system(name,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(name,'SFBlockType','MATLAB Function')));
% 冷启动后直接取真实闭环每一拍的未量化命令，逐帧用独立MATLAB路径核对12位输出。
in=Simulink.SimulationInput(name);
short=wa82_sim(in.setModelParameter('StopTime',num2str(10*c.frame*c.Ts,17)));
verify_drive(short.driveTrace66,c);fprintf('Native eight-frame DAC prefix passed.\n');
o=wa82_sim(in);f=o.angleCandidates;st=o.direction62;drive=o.driveTrace66;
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
