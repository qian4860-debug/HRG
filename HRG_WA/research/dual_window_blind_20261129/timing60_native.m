function report=timing60_native(project,folder)
% 在第59号原生闭环上增设多档角速率物理输入和双窗旁路发布门。保存可直接运行的带噪声斜坡工况。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
s=jsondecode(fileread(fullfile(fileparts(mfilename('fullpath')),'timing60_protocol.json')));
m='hrg_dual_window_blind_native';assert(~bdIsLoaded(m),'请先保存并关闭同名已打开的模型。');
c=timing60_physics(project,s.angles_deg(1),[0 8],s);[c.inputLevel,meta]=timing60_schedule(s,3);
c.p.noise_seed=meta.seeds(1);c.p.adc_dither_seeds=meta.seeds(2:3)';
temp=tempname;mkdir(temp);file=wa82_parameters(m,temp,struct('c',c));load_system(file);
guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
obs=[m '/Three angle observations/Candidate records/Causal angular rate'];gate=[obs '/Dual-window release'];
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));
save_system(m);fixture=gateUnitTest(gate,c);fprintf('原生发布门边界检查通过，开始全程斜坡闭环。\n');
o=wa82_sim(m); level=o.physicalLevel; assert(isequal(level,[c.inputLevel;c.inputLevel(end)]));
f=o.angleCandidates; row=o.release60; assert(isequal(size(row),[s.frames 8]));
angle=split_bias_angle(f(:,4),f(:,9),c.frame*c.Ts,c.splitCalibration,.05);
[pair,ready]=timing59_rates(f(:,1),angle,all(f(:,[7 8 10])==1,2),c.frame*c.Ts);
[expected,ok]=timing60_publish(pair,ready,s.neutral_mrad_s);native=row(:,1:4);
assert(isequal(ok,logical(row(:,5:8))) && isequal(isnan(native),~ok));
delta=max(abs(expected(ok)-native(ok)));assert(delta<1e-7);
report=struct('revision',s.revision,'sequence',3,'beta_deg',s.angles_deg(1),'offset_16',[0 8], ...
    'time_s',f(:,1),'release_rate_mrad_s',native,'publish_bits',ok*[1;2;4;8], ...
    'physical_level',level(1:end-1),'clip_ticks',o.clipTicks,'physical_ticks',round(c.duration/c.Ts)+1, ...
    'native_matlab_delta_mrad_s',delta,'gate_unit_cases',fixture);
clear guard
copyfile(file,fullfile(folder,[m '.slx']));fid=fopen(fullfile(folder,'timing60_native.json'),'w','n','UTF-8');assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));fprintf('原生机电斜坡及四档发布核验完成。\n');
end

function fixture=gateUnitTest(g,c)
% 用独立根输入驱动交付的同一个门，覆盖近零边界、零符号、不可用与非有限值。
pair=[0 0;.04 -.04;.05 -.05;.050001 -.05;.03 .06;NaN .02;Inf -.01;.05 0;-.09 -.04;.3 -.3;.2 .25;-.1 -.2;0 -.07];
ready=true(size(pair));ready(11,1)=false;ready(12,2)=false;n=size(pair,1);
matrix=[pair(:,1),double(ready(:,1)),pair(:,2),double(ready(:,2))];
o=wa82_fixture('hrg_dual_gate_directed_test',g,c,matrix,(0:n-1)',1);
[v,mask]=timing60_publish(pair,ready,c.neutral_mrad_s);assert(isequaln(o.release60,[v double(mask)]));
assert(isequal(mask(:,3)',logical([1 0 0 0 1 0 0 0 1 0 0 0 0])));
assert(isequal(mask(:,4)',logical([1 1 1 0 1 0 0 1 1 0 0 0 0])));
fixture=n;
end
