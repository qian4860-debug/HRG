function timing72_native(project,folder)
% 原生数字驱动分支，复用第71号Q12子系统。顶层输入为时隙、双轴Q24命令，输出依次为补偿、DAC码和更新后状态。
% 每个模型步代表一个物理拍，使用整数时间索引消除外部回放的浮点插值歧义。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
prior=fullfile(project,'research','dac_dyn_rtl_20261207');
name='hrg_drive72_native';
file=wa82_parameters(name,folder);
load_system(file);guard=onCleanup(@()close_system(name,0));
p=jsondecode(fileread(fullfile(folder,'timing72_probe1.json')));
lut=readmatrix(fullfile(prior,'rtl_lut_q12.txt'),'FileType','text');
cfg=jsondecode(fileread(fullfile(prior,'rtl_cfg_q12.json')));
ws=get_param(name,'ModelWorkspace');assignin(ws,'c',struct('Ts',1));
assignin(ws,'dynEnable',1);assignin(ws,'codeBp',-2048:2047);
for i=1:2
    axis=char('X'+i-1);
    assignin(ws,['dhatQ12' axis],lut(:,i)');assignin(ws,['tap' axis],p.tap_q24(:,i)');
    assignin(ws,['gRq' axis],cfg.gamma_rise_q12(i));assignin(ws,['gFq' axis],cfg.gamma_fall_q12(i));
    assignin(ws,['giRq' axis],cfg.ginv_rise_q12(i));assignin(ws,['giFq' axis],cfg.ginv_fall_q12(i));
    set_param([name '/Q12/Axis_' axis '/Carry Q12'],'Gain',num2str(cfg.glitch_q12(i)));
end
save_system(name,file);clear guard
load_system(file);guard=onCleanup(@()close_system(name,0)); %#ok<NASGU>
% 冷加载后只回放未补偿命令。期望的码、内部状态、补偿量均不接入模型。
allBlocks=find_system(name,'LookUnderMasks','all','Type','Block');
assert(~any(ismember(get_param(allBlocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(name,'SFBlockType','MATLAB Function')));
r=readmatrix(fullfile(folder,'drive72_active.txt'),'FileType','text');
idx=r(:,1)+1;t=(0:31999)';x=zeros(numel(t),2);x(idx,:)=r(:,2:3);
in=Simulink.SimulationInput(name);o=wa82_sim(in.setExternalInput([t mod(t,3200) x]));
y=o.yout;assert(isequal(size(y),[32000 6]));
err=sum(y(idx,:)~=r(:,4:9),1);off=mod(t,3200)>=800;
disp(err);assert(~any(err) && ~any(y(off,3:4),'all'));
for i=0:9
    anchor=i*3200+800;
    assert(all(y(anchor+(1:2400),5:6)==y(anchor,5:6),'all'));
end
out=struct('ticks',numel(t),'active',numel(idx),'off',nnz(off),'errors_by_column',err,'state_hold_errors',0);
fid=fopen(fullfile(folder,'timing72_native.json'),'w','n','UTF-8');assert(fid>=0);
g=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(out));clear g
disp('NATIVE72_PASS');
end
