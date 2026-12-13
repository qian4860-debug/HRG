function report=timing60_trace(project,folder)
% 从第一个明显速率数值差向前逐拍追踪，比较两侧量化前电压与实际转换码。临时原生探针只读信号。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
addpath(fullfile(project,'research','adc_robustness_20261123'), ...
    fullfile(project,'research','three_angle_observation_20261115'), ...
    fullfile(project,'research','causal_rate_windows_20261128'),'-end');
native=jsondecode(fileread(fullfile(folder,'timing60_native.json')));key=jsondecode(fileread(fullfile(folder,'timing60_key.json')));
blind=jsondecode(fileread(fullfile(folder,'timing60_blind.json')));
use=arrayfun(@(r)r.sequence==native.sequence && r.beta_deg==native.beta_deg && isequal(r.offset_16(:),native.offset_16(:)),key.rows);
assert(nnz(use)==1);id=key.rows(use).id;row=blind.rows([blind.rows.id]==id);
delta=abs(row.rate_mrad_s-native.release_rate_mrad_s(:,1:2));nf=find(any(delta>1e-8,2),1);assert(~isempty(nf));
name='hrg_gate_code_probe';assert(~bdIsLoaded(name));temp=tempname;mkdir(temp);file=fullfile(temp,[name '.slx']);
copyfile(fullfile(folder,'hrg_dual_window_blind_native.slx'),file);load_system(file);guard=onCleanup(@()close_system(name,0)); %#ok<NASGU>
c=getVariable(get_param(name,'ModelWorkspace'),'c');c.duration=nf*c.frame*c.Ts;assignin(get_param(name,'ModelWorkspace'),'c',c);
% 从已保存的原生物理矩阵重新构造预乘系数。两条链各算各自控制量，各自驱动 DAC。
fields=fieldnames(c.bank);sel=c.inputLevel(1:nf);
for i=1:size(c.bank.As,3)
    q=c;
    for j=1:numel(fields),field=fields{j};q.(field)=c.bank.(field)(:,:,i);end
    v=adc55_frame_kernel(q);v.adcDetect=c.detect*c.timingIQ;
    if i==1,K=v;else,K(i)=v;end %#ok<AGROW>
end
stream=adc55_stream(c);[obs,~,codes]=adc55_fast_run(c,K,stream,true,sel,true);clear stream K
dt=c.frame*c.Ts;angle=split_bias_angle(obs(:,4),obs(:,9),dt,c.splitCalibration,.05);
assert(max(abs(row.angle_rad(1:nf)-angle))<1e-12);
g=[name '/Converters'];probe(g,'ADC','ADC input with dither','ADC valid gate','Valid');
probe(g,'DAC','Startup or feedback drive','DAC drive gate','Drive');
o=wa82_sim(name);nrows=nf*c.n;assert(size(o.tapADC,1)==nrows && size(o.tapDAC,1)==nrows+1);
assert(isequaln(o.release60(:,1:4),native.release_rate_mrad_s(1:nf,:)) || ...
    (isequal(isnan(o.release60(:,1:4)),isnan(native.release_rate_mrad_s(1:nf,:))) && ...
    max(abs(o.release60(:,1:4)-native.release_rate_mrad_s(1:nf,:)),[],'all','omitnan')<1e-10));
adc=compare('ADC',o.tapADC,codes.adc,codes.adc_input_V,c.adcStep,c.validStart,c);
dac=compare('DAC',o.tapDAC(1:nrows,:),codes.dac,codes.dac_input_V,c.dacStep,0,c);
summary=[adc dac];found=find([summary.mismatched_scalar_codes]>0);assert(~isempty(found));
[~,first]=min([summary(found).first_tick0]);first=summary(found(first));
assert(abs(first.fast_code-first.native_code)==1 && first.fast_minus_threshold_LSB*first.native_minus_threshold_LSB<=0);
report=struct('blind_id',id,'first_rate_delta_above_1e_8_frame0',nf-1,'prefix_frames',nf, ...
    'scalar_codes_per_converter',2*nrows,'converters',summary,'earliest_converter',first.name, ...
    'earliest_tick0',first.first_tick0,'earliest_time_s',first.first_tick0*c.Ts);
fid=fopen(fullfile(folder,'timing60_trace.json'),'w','n','UTF-8');assert(fid>=0);clean=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));disp(first);
end

function probe(parent,tag,before,after,active)
% 只保留有效采样窗或驱动窗。ADC 在流水延迟前比较，DAC 在保持与门控之后比较。
name=['Observe ' tag];p=[parent '/' name];add_block('built-in/Subsystem',p);
add_block('simulink/Ports & Subsystems/Enable',[p '/Enable']);
% 量化前 X/Y、量化后 X/Y 共四路同步标量，窗使能单独接线。
for k=1:4
    field=sprintf('%s__%02d',['tap' tag],k);
    src=before;if k>2,src=after;end
    add_block('simulink/Ports & Subsystems/In1',[p '/' field],'PortDimensions','1');
    add_block('simulink/Sinks/To Workspace',[p '/log ' field],'VariableName',field,'SaveFormat','Array','MaxDataPoints','inf');
    add_line(p,[field '/1'],['log ' field '/1']);
    add_line(parent,sprintf('%s %02d/1',src,1+mod(k-1,2)),sprintf('%s/%d',name,k),'autorouting','on');
end
add_line(parent,[active '/1'],[name '/Enable'],'autorouting','on');
end

function rec=compare(name,native,fast,input,step,slot,c)
% 记录物理时间最早的异码，在 LSB 单位下保留距相邻码判决边界的带符号距离。
code=round(native(:,3:4)/step);different=code~=fast;first=find(any(different,2),1);
rec=struct('name',name,'mismatched_scalar_codes',nnz(different),'first_tick0',NaN,'first_frame0',NaN, ...
    'channel',NaN,'fast_code',NaN,'native_code',NaN,'fast_input_V',NaN,'native_input_V',NaN, ...
    'fast_minus_threshold_LSB',NaN,'native_minus_threshold_LSB',NaN);
if isempty(first),return;end
axis=find(different(first,:),1);rec.channel=axis;rec.first_frame0=floor((first-1)/c.n);rec.first_tick0=rec.first_frame0*c.frame+slot+mod(first-1,c.n);
rec.fast_code=fast(first,axis);rec.native_code=code(first,axis);
rec.fast_input_V=input(first,axis);rec.native_input_V=native(first,axis);edge=(rec.fast_code+rec.native_code)/2;
rec.fast_minus_threshold_LSB=rec.fast_input_V/step-edge;rec.native_minus_threshold_LSB=rec.native_input_V/step-edge;
end
