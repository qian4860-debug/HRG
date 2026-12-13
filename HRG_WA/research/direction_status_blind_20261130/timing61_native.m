function report=timing61_native(project,folder)
% 原生图同时输出完整长窗数值和三态方向，与使用同一条件的硬拒发门对拍。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
here=fileparts(mfilename('fullpath'));s=jsondecode(fileread(fullfile(here,'timing61_protocol.json')));
cal=jsondecode(fileread(fullfile(here,'timing61_calibration.json')));L=cal.limits_mrad_s(:)';
m='hrg_direction_status_native';assert(~bdIsLoaded(m),'请先保存并关闭已打开的同名模型。');
c=timing61_physics(project,s,s.holdout.angles_deg(1),[0 8],'holdout');
c.directionD=L(1);c.directionZ=L(2);[c,~]=configure(c,s,5);
tmp=tempname;mkdir(tmp);file=wa82_parameters(m,tmp,struct('c',c));load_system(file);
guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
base=[m '/Three angle observations/Candidate records/Causal angular rate'];gate=[base '/Direction status'];
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));
save_system(m);fixtures=directed(gate,c,L);rows={};
for k=[5 3]
    [run,meta]=configure(c,s,k);in=Simulink.SimulationInput(m);in=in.setVariable('c',run,'Workspace',m);
    o=wa82_sim(in);f=o.angleCandidates;record=o.direction61;windows=o.causalScore;old=o.release60;
    pair=windows(:,[3 5]);ready=logical(windows(:,[4 6]));[v,d,num,known]=timing61_release(pair,ready,L);
    assert(isequal(size(record),[s.holdout.frames 6]));
    assert(isequaln(record,[v(:,4) num(:,4) d(:,4) known(:,4) v(:,3) num(:,3)]));
    measured=[logical(old(:,6)),logical(old(:,8)),logical(record(:,6)),logical(record(:,2))];
    claims=[measured(:,1)&pair(:,2)~=0,measured(:,2)&pair(:,2)~=0,logical(record(:,4)),logical(record(:,4))];
    assert(isequal(measured,num) && isequal(claims,known));
    idx=o.physicalLevel;assert(isequal(idx,[run.inputLevel;run.inputLevel(end)]));grid=run.rateGrid_urad_s(:);
    rows{end+1}=struct('seq',k,'beta_deg',s.holdout.angles_deg(1),'offset_16',[0 8],'family',meta.family, ...
        't',f(:,1),'rate_pair',pair,'physical_urad_s',grid(idx(1:end-1)),'clip_ticks',o.clipTicks, ...
        'tag_value',record(:,1),'tag_direction',record(:,3),'numeric_bits',double(measured)*[1;2;4;8], ...
        'direction_bits',double(claims)*[1;2;4;8]); %#ok<AGROW>
    fprintf('Native %s: %d frames, %d direction confirmations.\n',meta.family,size(f,1),nnz(claims(:,4)));
end
report=struct('revision',s.revision,'limits_mrad_s',L,'fixture_cases',fixtures,'runs',[rows{:}]);clear guard
copyfile(file,fullfile(folder,[m '.slx']));fid=fopen(fullfile(folder,'timing61_native.json'),'w','n','UTF-8');assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report));
end

function [cfg,meta]=configure(cfg,s,k)
[idx,meta]=timing61_schedule(s,k,cfg.rateGrid_urad_s);cfg.inputLevel=idx;cfg.p.noise_seed=meta.seeds(1);cfg.p.adc_dither_seeds=meta.seeds(2:3)';
end

function count=directed(g,c,L)
% 对同一原生子系统施加刚好等于 Z/D、刚刚跨界、负向及逐个撤销质量位的用例。
D=L(1);Z=L(2);assert(D>Z && Z>0);e=8*eps(max(L));
pair=[0 0;Z Z;Z+e Z+e;-Z -Z;-Z-e -Z-e;0 D;-e D;0 -D;e -D;.3 .3;.3 .3;.01 .01];
ok=true(size(pair));ok(10,1)=false;ok(11,2)=false;count=size(pair,1);
matrix=[pair(:,1),double(ok(:,1)),pair(:,2),double(ok(:,2))];
o=wa82_fixture('hrg_direction_status_test',g,c,matrix,(0:count-1)',1);
[v,d,n,k]=timing61_release(pair,ok,L);
assert(isequaln(o.direction61,[v(:,4) n(:,4) d(:,4) k(:,4) v(:,3) n(:,3)]));
assert(isequal(d(1:11,4)',[0 0 1 0 -1 1 0 -1 0 0 0]));
end
