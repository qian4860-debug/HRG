function verify_timing65_dac_native(project,folder)
% 在同一原生表头、同一留出角和同一组扰动上对比 14/16 位 DAC。仅改量化步长，保持原输出电压上下限。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
m='hrg_zero_angle_attribution_native';assert(~bdIsLoaded(m),'请先保存并关闭同名模型。');
load_system(fullfile(folder,[m '.slx']));guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
saved=getVariable(get_param(m,'ModelWorkspace'),'c');s=jsondecode(fileread(fullfile(folder,'timing65_protocol.json')));
beta=s.holdout_angles_deg(1);seed=s.holdout_seeds(1,:);z=timing65_setup(project,s,beta,0,0,seed);
base=timing65_setup(project,s,beta,.05,0,seed);base.inputLevel=2*ones(s.frames,1);
for field={'Ad','Bd','Af','As','pickoff'}
    n=field{1};base.bank.(n)=cat(3,z.(n),base.(n));
end
for field={'dirD','dirZ','phaseRef','phaseKnots','residualTable'}
    n=field{1};base.(n)=saved.(n);
end
rows=cell(1,2);bits=[14 16];dt=1/s.frame_rate_Hz;
for i=1:2
    c=base;c.dacStep=base.dacStep/2^(bits(i)-14);
    si=Simulink.SimulationInput(m);si=si.setVariable('c',c,'Workspace',m);o=wa82_sim(si);f=o.angleCandidates;
    old=o.causalScore;status=o.direction62;r=[old(:,[3 5]) status(:,3)];ok=isfinite(r);
    [v,d]=timing62_release(r,ok,c.dirD,c.dirZ);assert(isequaln(v,status(:,1)) && isequal(d,status(:,5:8)));
    good=all(f(:,[5:8 10])==1,2);ang=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
    ref=timing59_rates(f(:,1),ang,good,dt,s.windows_s(:)');delta=max(abs(ref(ok)-r(ok)));
    assert(all(good) && delta<1e-7 && ~any(o.clipTicks) && all(o.physicalLevel==2) && size(f,1)==s.frames);
    rows{i}=struct('dac_bits',bits(i),'beta_deg',beta,'rep',1,'seeds',seed,'speed_mrad_s',0,'t',f(:,1),'az4',f(:,4), ...
        'raw_rad',f(:,9),'rates',r,'direction',d,'dac_step_V',c.dacStep,'dac_rails_V',[c.dacMin c.dacMax], ...
        'clip_ticks',o.clipTicks,'own_max_delta_mrad_s',delta);
    late=5101:6800;fprintf('DAC %d native late false %d, %d of %d.\n',bits(i),nnz(d(late,1)),nnz(d(late,2)),numel(late));
end
fid=fopen(fullfile(folder,'timing65_dac_native.json'),'w','n','UTF-8');assert(fid>=0);
writer=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('revision',s.revision,'rows',[rows{:}]))); %#ok<NASGU>
end
