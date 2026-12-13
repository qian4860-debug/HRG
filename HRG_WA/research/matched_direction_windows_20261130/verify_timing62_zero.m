function verify_timing62_zero(project,folder,angleIndex)
% 揭盲后对静止误宣向做定点复核。两角共用第一组静止种子及 Y 半拍时序，直接从已交付原生模型运行。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    angleIndex (1,:) double {mustBeMember(angleIndex,[1,2])}=[1 2]
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
here=fileparts(mfilename('fullpath'));s=jsondecode(fileread(fullfile(here,'timing62_protocol.json')));
addpath(fullfile(project,'research','direction_status_blind_20261130'),'-end');
m='hrg_matched_direction_windows_native';assert(~bdIsLoaded(m),'请先保存并关闭同名模型。');
load_system(fullfile(folder,[m '.slx']));guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
saved=getVariable(get_param(m,'ModelWorkspace'),'c');
for j=angleIndex
    beta=s.holdout.angles_deg(j);c=timing61_physics(project,s,beta,[0 8],'holdout');
    c.dirD=saved.dirD;c.dirZ=saved.dirZ;c.windowFrames=saved.windowFrames;c.fit480=saved.fit480;
    k=11;[c.inputLevel,meta]=timing61_schedule(s,k,c.rateGrid_urad_s);
    c.p.noise_seed=meta.seeds(1);c.p.adc_dither_seeds=meta.seeds(2:3)';
    in=Simulink.SimulationInput(m);in=in.setVariable('c',c,'Workspace',m);o=wa82_sim(in);
    f=o.angleCandidates;log=o.direction62;old=o.causalScore;r=[old(:,[3 5]) log(:,3)];
    ok=logical([old(:,[4 6]) log(:,4)]);[v,d]=timing62_release(r,ok,c.dirD,c.dirZ);
    assert(isequaln(log,[v isfinite(v) r(:,3) ok(:,3) d]) && size(r,1)==s.holdout.frames);
    grid=c.rateGrid_urad_s(:);ix=o.physicalLevel;
    assert(isequal(ix,[c.inputLevel;c.inputLevel(end)]) && all(grid(ix)==0) && ~any(o.clipTicks));
    good=all(f(:,[7 8 10])==1,2);dt=c.Ts*c.frame;angle=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
    [ref,ready]=timing59_rates(f(:,1),angle,good,dt,s.windows_s(:)');assert(isequal(ok,ready));
    delta=max(abs(ref(ready)-r(ready)));assert(delta<1e-7);
    row=struct('seq',k,'beta_deg',beta,'offset_16',[0 8],'family',meta.family,'seeds',meta.seeds, ...
        't',f(:,1),'physical_urad_s',grid(ix(1:end-1)),'rates',r,'numeric',log(:,1),'numeric_valid',logical(log(:,2)), ...
        'direction',log(:,5:8),'ready_bits',ok*[1;2;4],'clip_ticks',o.clipTicks,'own_angle_fit_max_delta',delta);
    fid=fopen(fullfile(folder,sprintf('timing62_zero_native_%d.json',j)),'w','n','UTF-8');assert(fid>=0);
    writer=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('revision',s.revision,'run',row)));clear writer
    use=(1:s.holdout.frames)'>s.scoring.zero_skip_frames;fprintf('Static %.5f deg: %d/%d, %d/%d.\n', ...
        beta,nnz(d(use,1)),nnz(use),nnz(d(use,2)),nnz(use));
end
end
