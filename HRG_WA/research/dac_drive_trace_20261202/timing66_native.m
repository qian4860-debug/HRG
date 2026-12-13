function timing66_native(project,folder)
% 从第65号原生闭环派生只读 DAC 探针。在同一镜像初角、种子和物理频差下分别运行 14/16 位。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
prior=fullfile(project,'research','zero_angle_attribution_20261201');addpath(prior,'-end');
s=jsondecode(fileread(fullfile(prior,'timing65_protocol.json')));
seed=[90172651 92815657 94923709];angles=[32.578125 57.421875];bits=[14 16];nPrefix=8;
name='hrg_dac_drive_trace_native';assert(~bdIsLoaded(name),'请先保存并关闭同名模型。');
% 在临时目录构建，四次端到端运行全部通过才替换交付文件。
temp=tempname;mkdir(temp);file=wa82_parameters(name,temp);
load_system(file);guard=onCleanup(@()close_system(name,0));
ws=get_param(name,'ModelWorkspace');saved=getVariable(ws,'c');
blocks=find_system(name,'LookUnderMasks','all','FollowLinks','on','Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(name,'SFBlockType','MATLAB Function')));
rows=cell(1,4);pairs=cell(1,2);
for j=1:numel(angles)
    % 物理矩阵沿用既有双频差库，全程选中 50 mHz，输出日程长 6800 帧。
    z=timing65_setup(project,s,angles(j),0,0,seed);
    base=timing65_setup(project,s,angles(j),.05,0,seed);
    for field={'Ad','Bd','Af','As','pickoff'}
        n=field{1};base.bank.(n)=cat(3,z.(n),base.(n));
    end
    base.inputLevel=2*ones(s.frames,1);
    for field={'dirD','dirZ','phaseRef','phaseKnots','residualTable'}
        n=field{1};base.(n)=saved.(n);
    end
    base.probeFrames=nPrefix;
    for k=1:numel(bits)
        c=base;c.dacStep=base.dacStep/2^(bits(k)-14);c.p.dac_bits=bits(k);
        if j==1 && k==1,assignin(ws,'c',c);save_system(name);end
        in=Simulink.SimulationInput(name);in=in.setVariable('c',c,'Workspace',name);
        o=wa82_sim(in);p=o.driveTrace66;f=o.angleCandidates;old=o.causalScore;status=o.direction62;
        expected=(0:c.n-1)'+(0:nPrefix-1)*c.frame;
        ticks=round(p(:,1)/c.Ts);assert(isequal(ticks,expected(:)) && max(abs(ticks*c.Ts-p(:,1)))<1e-13);
        cmd=p(:,2:3);out=p(:,4:5);err=p(:,6:7);codes=round(out/c.dacStep);
        assert(isequal(out,codes*c.dacStep) && isequal(err,out-cmd));
        assert(isequal(out,min(c.dacMax,max(c.dacMin,round(cmd/c.dacStep)*c.dacStep))));
        assert(~any(o.clipTicks) && size(f,1)==s.frames && all(f(:,[5:8 10])==1,'all') && all(o.physicalLevel==2));
        r=[old(:,[3 5]) status(:,3)];ok=isfinite(r);
        [v,d]=timing62_release(r,ok,c.dirD,c.dirZ);assert(isequaln(v,status(:,1)) && isequal(d,status(:,5:8)));
        late=5101:6800;
        rows{2*j-2+k}=struct('beta_deg',angles(j),'speed_mrad_s',0,'dac_bits',bits(k),'step_V',c.dacStep, ...
            'cmd_V',cmd,'applied_V',out,'codes',codes,'error_V',err,'az4_rad',f(:,2:4), ...
            'rate480_mrad_s',r(:,3),'late_rate480_mean_mrad_s',mean(r(late,3)), ...
            'late_false480',nnz(d(late,2)),'late_frames',numel(late),'clip_ticks',o.clipTicks);
        fprintf('Native %.6f deg DAC%d late false %d/%d, rate %.8g mrad/s.\n',angles(j),bits(k),nnz(d(late,2)),numel(late),mean(r(late,3)));
    end
    a=rows{2*j-1};b=rows{2*j};delta=b.applied_V-a.applied_V;
    first=find(any(delta~=0,2),1);assert(~isempty(first) && isequal(a.cmd_V(1:first,:),b.cmd_V(1:first,:)));
    % 码宽不同，比较两 DAC 向机械环节施加的伏特值；再单独比较反馈后的命令。
    firstFeedback=find(any(abs(a.cmd_V-b.cmd_V)>1e-12,2),1);assert(~isempty(firstFeedback) && firstFeedback>first);
    az=atan2(sin(b.az4_rad-a.az4_rad),cos(b.az4_rad-a.az4_rad));
    pairs{j}=struct('beta_deg',angles(j),'first_voltage_tick0',ticks(first),'first_voltage_time_s',ticks(first)*c.Ts, ...
        'command_V',a.cmd_V(first,:),'applied14_V',a.applied_V(first,:),'applied16_V',b.applied_V(first,:), ...
        'delta16_minus14_V',delta(first,:),'feedback_cmd_tolerance_V',1e-12,'first_feedback_cmd_tick0',ticks(firstFeedback), ...
        'first_mech_frame0_above_1e_10_rad',find(abs(az(:,1))>1e-10,1)-1, ...
        'late_peak_abs_az4_delta_rad',max(abs(az(late,:)),[],1));
end
summary=struct('seeds',seed,'physical_split_Hz',.05,'adc_bits',16,'adc_step_V',base.adcStep, ...
    'dac_rails_V',[base.dacMin base.dacMax],'Ts_s',c.Ts,'frame_ticks',c.frame,'B',c.B,'drive_ticks0',ticks, ...
    't_frame_s',f(:,1),'angle_order',{{'mechanical','C/V','ADC'}},'pairs',[pairs{:}],'rows',[rows{:}]);
clear guard;copyfile(file,fullfile(folder,[name '.slx']));
target=[tempname(folder) '.json'];fid=fopen(target,'w','n','UTF-8');assert(fid>=0);
writer=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(summary));clear writer
[ok,msg]=movefile(target,fullfile(folder,'timing66_native.json'),'f');assert(ok,msg);
end
