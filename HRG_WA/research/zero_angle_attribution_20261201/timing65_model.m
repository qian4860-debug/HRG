function timing65_model(project,folder)
% 从第62号原生闭环派生可观测模型。原始、扣除及补偿后速率均来自实际信号，角度查表仅读在线观测。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
s=jsondecode(fileread(fullfile(folder,'timing65_protocol.json')));tab=jsondecode(fileread(fullfile(folder,'timing65_training.json')));
prior=fullfile(project,'research','matched_direction_windows_20261130');g=jsondecode(fileread(fullfile(prior,'timing62_calibration.json')));
m='hrg_zero_angle_attribution_native';assert(~bdIsLoaded(m),'请保存并关闭同名模型。');
default=configuration(project,s,tab,g,34.21875,.05);
temp=tempname;mkdir(temp);file=wa82_parameters(m,temp,struct('c',default));
load_system(file);guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
p=[m '/Three angle observations/Candidate records/Causal angular rate'];
sub=[p '/Measured phase residual'];
allBlocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(allBlocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));save_system(m);cases=lookupTest(sub,default,tab);
rows=cell(1,2);angles=[34.21875 55.78125];splits=[.05 0];dt=1/s.frame_rate_Hz;
for j=1:2
    c=configuration(project,s,tab,g,angles(j),splits(j));in=Simulink.SimulationInput(m);in=in.setVariable('c',c,'Workspace',m);
    o=wa82_sim(in);f=o.angleCandidates;old=o.causalScore;base=o.direction62;log=o.lookup65;diag=o.diagnostic65;
    good=all(f(:,[5:8 10])==1,2);ok=logical([old(:,[4 6]),base(:,4)]);rates=[old(:,[3 5]),base(:,3)];
    [v,b,h,bias,inside]=timing65_direction(rates,ok,f(:,4),tab,c.dirD,c.dirZ);
    assert(isequaln(v,base(:,1)) && isequal(b,base(:,5:8)) && isequal(h,log(:,4:7)) && isequal(inside,logical(log(:,2))));
    assert(isequal(isfinite(bias),isfinite(log(:,3))) && max(abs(bias(inside)-log(inside,3)))<1e-10);
    rawRates=timing59_rates(f(:,1),f(:,9),good,dt,s.windows_s(:)');
    corrected=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,splits(j));
    cmp=timing59_rates(f(:,1),corrected,good,dt,s.windows_s(:)');
    expect=[rawRates(:,2:3),rawRates(:,3)-cmp(:,3),cmp(:,3)];avail=isfinite(expect);
    assert(isequal(avail,isfinite(diag)) && isequal(ok,isfinite(cmp)));
    delta=max([abs(expect(avail)-diag(avail));abs(rates(ok)-cmp(ok))]);assert(delta<1e-7);
    assert(all(good) && ~any(o.clipTicks) && isequal(o.physicalLevel,[c.inputLevel;c.inputLevel(end)]));
    rows{j}=struct('beta_deg',angles(j),'split_Hz',splits(j),'rep',1,'t',f(:,1),'raw_rad',f(:,9),'az4',f(:,4),'rates',rates, ...
        'diag',diag,'base',b,'lookup',log,'clip_ticks',o.clipTicks,'own_max_delta_mrad_s',delta);
    fprintf('Native angle %.5f, split %.0f mHz, %d frames.\n',angles(j),1000*splits(j),size(f,1));
end
clear guard;copyfile(file,fullfile(folder,[m '.slx']));
fid=fopen(fullfile(folder,'timing65_native.json'),'w','n','UTF-8');assert(fid>=0);
writer=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('revision',s.revision,'fixture_count',cases,'runs',[rows{:}]))); %#ok<NASGU>
end

function c=configuration(project,s,tab,g,beta,split)
% 两份物理矩阵分别来自 0、50 mHz，静止输入在同一轨迹全程选择其中一份。同步切换标定列。
seed=s.paired_seeds(1,:);z=timing65_setup(project,s,beta,0,0,seed);f=timing65_setup(project,s,beta,.05,0,seed);
if split==0,c=z;else,c=f;end
for field={'Ad','Bd','Af','As','pickoff'}
    n=field{1};c.bank.(n)=cat(3,z.(n),f.(n));
end
c.inputLevel=repmat(1+(split~=0),s.frames,1);c.dirD=g.D(:)';c.dirZ=g.Z;
c.phaseRef=tab.ref_rad;c.phaseKnots=tab.knots_rad(:)';c.residualTable=tab.residual_mrad_s(:)';
end

function count=lookupTest(q,c,tab)
% 从实际原生子系统复制测试件。检验所有节点、节点中间、域外、绕周及撤去有效位。
% 参考相位置零便于直接检查端点，另外送入绕周的内点。常数表仍采用训练所得原值。
c.phaseRef=0;tab.ref_rad=0;k=c.phaseKnots(:);mid=(k(1:end-1)+k(2:end))/2;
az=[k;mid;k(1)-1e-4;k(end)+1e-4;mid(1)+2*pi;repmat(mid(end),3,1)];count=numel(az);ok=true(count,3);
for j=1:3,ok(end-3+j,j)=false;end
r=repmat([.03 .025 .022],count,1);
input=[az r(:,1) ok(:,1) r(:,2) ok(:,2) r(:,3) ok(:,3)];t=(0:count-1)';
o=wa82_fixture('hrg_phase_residual_fixture',q,c,input,t,1);
log=o.lookup65;[~,~,d,b,support]=timing65_direction(r,ok,az,tab,c.dirD,c.dirZ);
assert(isequal(isfinite(log(:,3)),support) && isequal(log(:,4:7),d) && max(abs(log(support,3)-b(support)))<1e-10);
assert(~any(support(numel(k)+numel(mid)+(1:2))) && support(end-3));
end
