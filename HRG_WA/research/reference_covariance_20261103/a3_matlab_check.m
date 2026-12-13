function report=a3_matlab_check(project)
% 独立MATLAB白噪声线性试验，以及原生有状态S函数对Python参考管理器。
root=fileparts(mfilename('fullpath'));
if nargin<1
    project=root;
    while ~isfolder(fullfile(project,'HRG_WA_simulink','piezo_v10'))
        upper=fileparts(project); assert(~strcmp(project,upper),'请传入 HRG_WA 根目录'); project=upper;
    end
end
src=fullfile(project,'research','reference_covariance_20261103');
for folder={'models',fullfile('evidence','scalar82')}
    if ~isfolder(fullfile(root,folder{1})), mkdir(fullfile(root,folder{1})); end
end
addpath(root);input=jsondecode(fileread(fullfile(src,'evidence','matlab_covariance_input.json')));
if ~isfolder(fullfile(root,'models')),mkdir(fullfile(root,'models'));end
reports=[];
for c=1:numel(input.cases)
 p=input.cases(c);indices=p.sample_indices(:)+1;N=max(indices);trials=input.monte_carlo_trials;
 rng(input.seed+c,'twister');theta=zeros(numel(indices),trials);t=(0:N-1)'/p.sample_rate_Hz;
 for first=1:64:trials
  count=min(64,trials-first+1);total=zeros(numel(indices),count);
  for j=1:2
   x=p.noise_sigma_V*randn(N,count);
   if iscell(p.inverse_sos),sections=p.inverse_sos{j};else,sections=p.inverse_sos(j,:);end
   for k=1:numel(sections),sec=sections(k);x=filter(sec.b(:)',sec.a(:)',x,[],1);end
   x=x.*(2*exp(-2i*pi*p.carrier_Hz*t));
   for stage=1:2
    accum=[zeros(p.window_samples,count);cumsum(x,1)];
    x=(accum(p.window_samples+1:end,:)-accum(1:end-p.window_samples,:))/p.window_samples;
   end
   total=total+p.projection_sensitivity(:,j).*real(exp(-1i*p.projection_phase_phi(:)).*x(indices,:));
  end
  theta(:,first:first+count-1)=total;
 end
 observed=cov(theta');relative=var(theta-theta(1,:),0,2);expected=p.expected_relative_variance(:);
 ratio=relative(2:end)./expected(2:end);
 covariance_difference=norm(observed-p.expected_covariance,'fro')/norm(p.expected_covariance,'fro');
 assert(covariance_difference<.35 && all(abs(ratio-1)<.35));
 reports=[reports;struct('window_samples',p.window_samples,'trials',trials,...
  'covariance_relative_difference',covariance_difference,'relative_variance_observed_to_predicted',ratio',...
  'scope','独立filter/cumsum对白噪声线性投影协方差；非非线性角度或硬件统计认证')]; %#ok<AGROW>
end
writej(fullfile(root,'evidence','scalar82','matlab_noise_scoreboard.json'),struct('cases',reports));
% 原生状态机模型：质量/协方差输入来自处理器，S函数实际执行分支、偏置和状态更新。
cfg=jsondecode(fileread(fullfile(src,'config.json')));a2=jsondecode(fileread(fullfile(fileparts(src),'causal_deembedding_20261103','config.json')));
names=fieldnames(a2);for k=1:numel(names),if ~isfield(cfg,names{k}),cfg.(names{k})=a2.(names{k});end,end
cfg.demod_window_samples=240;
cases={'case_005','case_016','case_017','case_019'};labels={'Noise500u','ShortGap','LongGap','InitialGap'};
name='hrg_wa_a3_reference_manager';if bdIsLoaded(name),close_system(name,0);end
load_system('simulink');new_system(name);mws=get_param(name,'ModelWorkspace');assignin(mws,'a3_cfg',cfg);
set_param(name,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep','.001','StopTime','1.999',...
 'ReturnWorkspaceOutputs','on','InitFcn','addpath(fileparts(fileparts(get_param(bdroot,''FileName''))));');
expected=[];
signals={'tick','angle','healthy','quality','latency'};
channels={'global','published','valid','count','lost','segment','local','event','retained'};
for k=1:numel(cases)
    v=readmatrix(fullfile(src,'evidence','window_240',[cases{k} '_manager_scoreboard.csv']));
    source=v(:,1:5);
    % 未就绪质量 NaN 使用超预算码，期待值的 NaN 掩码保持不变。
    source(~isfinite(source(:,4)),4)=1e9; assert(all(isfinite(source),'all'));
    expected=[expected v(:,6:14)]; %#ok<AGROW>
    offset=mod(k-1,2)*950; y=floor((k-1)/2)*525;
    tag=labels{k}; mgr=['Manager_' tag];
    add_block('simulink/User-Defined Functions/Level-2 MATLAB S-Function',[name '/' mgr],...
        'FunctionName','a3_reference_sfun','Parameters','a3_cfg',...
        'Position',[offset+270 y+60 offset+470 y+420]);
    for i=1:5
        id=[tag '_' signals{i}]; yy=y+85+(i-1)*70;
        assignin(mws,id,timeseries(source(:,i),(0:size(v,1)-1)'*.001));
        add_block('simulink/Sources/From Workspace',[name '/' id],'VariableName',id,...
            'SampleTime','.001','Interpolate','off','ShowName','off',...
            'OutputAfterFinalValue','Holding final value','Position',[offset+10 yy offset+180 yy+30]);
        ln=add_line(name,[id '/1'],[mgr '/' num2str(i)],'autorouting','on'); set_param(ln,'Name',signals{i});
    end
    sk=['Scope_' tag];
    add_block('simulink/Sinks/Scope',[name '/' sk],'NumInputPorts','9','OpenAtSimulationStart','off',...
        'Position',[offset+790 y+58 offset+848 y+425]);
    for i=1:9
        id=[tag '_' channels{i}]; yy=y+44+i*41;
        add_block('simulink/Sinks/To Workspace',[name '/' id],'VariableName',id,...
            'ShowName','off','SaveFormat','Timeseries','Position',[offset+552 yy offset+722 yy+23]);
        add_line(name,[mgr '/' num2str(i)],[id '/1'],'autorouting','on');
        add_line(name,[mgr '/' num2str(i)],[sk '/' num2str(i)],'autorouting','on');
    end
end
set_param(name,'ZoomFactor','FitSystem');
model=fullfile(root,'models',[name '.slx']);save_system(name,model);
audit=scalar_audit(name);out=sim(name);actual=zeros(size(expected));
for k=1:numel(cases)
    for i=1:9
        y=out.get([labels{k} '_' channels{i}]);
        actual(:,9*(k-1)+i)=y.Data(:);
    end
end
assert(isequal(size(actual),size(expected)) && isequal(isnan(actual),isnan(expected)));
mask=isfinite(expected);difference=max(abs(actual(mask)-expected(mask)));assert(difference<1e-10);
report=struct('audit',audit,'frames',size(actual,1),'cases',4,'outputs_per_case',9,'maximum_absolute_difference',difference,'NaN_masks_match',true,...
 'scope','S函数状态机独立实现；不含完整前端/协方差实时成本或控制闭环');
writej(fullfile(root,'evidence','scalar82','simulink_scoreboard.json'),report);
print(['-s' name],'-dpng','-r120',fullfile(root,'models','a3_structure82.png'));close_system(name,0);
fprintf('A3 MATLAB noise covariance and Simulink reference state checks passed; max difference %.5g\n',difference);
end
function writej(path,v)
fid=fopen(path,'w','n','UTF-8');assert(fid>0);cleanup=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(v));
end


function audit=scalar_audit(m)
% 逐层审查可见端口，诊断与时序输出也必须为单个实数。
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','off','Type','Block');
types=get_param(blocks,'BlockType');
assert(~any(ismember(types,{'Mux','Demux','BusCreator','BusSelector','BusAssignment','Selector','StateSpace','MATLABFcn'})));
feval(m,[],[],[],'compile');
cleanup=onCleanup(@()feval(m,[],[],[],'term')); ports=0;
for j=1:numel(blocks)
    b=blocks{j}; w=get_param(b,'CompiledPortWidths'); q=[w.Inport(:);w.Outport(:)];
    assert(all(q==1),'检测到非标量端口 %s',b); ports=ports+numel(q);
    t=get_param(b,'CompiledPortDataTypes');
    assert(~any(startsWith([t.Inport(:);t.Outport(:)],'Bus:')));
end
audit=struct('blocks',numel(blocks),'scalar_ports',ports,'non_scalar',0);
end
