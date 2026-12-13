function timing68_native(project,folder)
% 用原生元件重建12位带通误差反馈。回放八帧真实闭环的量化前电压，关断2400拍保持两级误差。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
name='hrg_bp_nsd_native';assert(~bdIsLoaded(name),'请先关闭同名模型。');
prior=fullfile(project,'research','zero_angle_attribution_20261201');addpath(prior,'-end');
s=jsondecode(fileread(fullfile(prior,'timing65_protocol.json')));s.frames=8;
spec=jsondecode(fileread(fullfile(folder,'timing68_protocol.json')));
[c,K]=timing65_setup(project,s,spec.archived_angles_deg(2),spec.split_Hz,0,spec.seed_rows(1,:));
c.dacStep=2^-12;c.p.dac_bits=12;stream=adc55_stream(c);
p=struct('shape',true,'dither',false,'step',c.dacStep,'low_code',-2048,'high_code',2047, ...
    'coefficient',2-2^-14-2^-20,'project',2/c.n*K.drive');
[~,st,drive]=adc55_fast_run(c,K,stream,true,ones(s.frames,1),true,@(v,h)timing68_quantize(v,h,p));
assert(~st.drive_quantizer.clipped_samples && ~st.adc_clip_ticks && ~st.dac_clip_ticks);
n=s.frames*c.frame;on=mod((0:n-1)',c.frame)<c.n;
raw=zeros(n,2);raw(on,:)=drive.dac_input_V/c.dacStep;
% 保存回放输入与参数。查表仅读量化前信号和时隙使能，模型中不保存期望输出码。
file=wa82_parameters(name,folder,struct('stimulusLSB',raw,'driveOn',double(on),'Ts',c.Ts,'alpha',p.coefficient));
load_system(file);guard=onCleanup(@()close_system(name,0)); %#ok<NASGU>
assert(isempty(find_system(name,'SFBlockType','MATLAB Function')));
blocks=find_system(name,'Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
out=wa82_sim(name);z=out.native68;
assert(isequal(size(z),[n 7]) && isequal(z(:,7),double(on)));
delta=z(on,1:2)-drive.dac;assert(~any(delta,'all') && ~any(z(~on,1:2),'all'));
% 每拍读取寄存器旧值，据此复算下一拍。检查关断保持和所有帧边界。
next=z(:,3:6);next(on,:)=[raw(on,:)+p.coefficient*z(on,3:4)-z(on,5:6)-z(on,1:2) z(on,3:4)];
assert(isequal(next(1:end-1,:),z(2:end,3:6)) && ~any(z(1,3:6)));
result=struct('frames',s.frames,'beta_deg',spec.archived_angles_deg(2),'alpha',p.coefficient, ...
    'active_ticks',nnz(on),'inactive_ticks',nnz(~on),'axis_sample_mismatches',nnz(delta), ...
    'state_mismatches',nnz(next(1:end-1,:)~=z(2:end,3:6)),'nonzero_axis_samples',nnz(z(:,1:2)));
assert(result.nonzero_axis_samples>0);
fid=fopen(fullfile(folder,'timing68_native.json'),'w','n','UTF-8');assert(fid>=0);writer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(result));disp(result);
end
