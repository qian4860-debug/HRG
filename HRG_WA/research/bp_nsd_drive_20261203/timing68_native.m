function timing68_native(project,folder)
% 用原生元件重建12位带通误差反馈。回放八帧真实闭环的量化前电压，关断2400拍保持两级误差。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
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
load_system('simulink');new_system(name);guard=onCleanup(@()close_system(name,0));
ws=get_param(name,'ModelWorkspace');assignin(ws,'stimulusLSB',raw);assignin(ws,'driveOn',double(on));
assignin(ws,'Ts',c.Ts);assignin(ws,'alpha',p.coefficient);
set_param(name,'Solver','FixedStepDiscrete','FixedStep','Ts','StopTime','(numel(driveOn)-1)*Ts', ...
    'ReturnWorkspaceOutputs','on','SaveOutput','off','SaveTime','off','BlockReduction','off', ...
    'Description','八帧双轴输入来自快速模型。仅驱动窗更新残差，关断窗强制零码。Scope 按 X/Y 同步显示，单位 LSB。');
put('Constant','One',[25 32 55 58],'Value','1');
put('Sum','Next tick',[95 25 125 65],'Inputs','++');
put('UnitDelay','Tick',[165 25 220 65],'SampleTime','Ts');
wire('One',1,'Next tick',1);wire('Next tick',1,'Tick',1);wire('Tick',1,'Next tick',2);
names={'Raw X','Raw Y','Drive window'};values={'stimulusLSB(:,1)','stimulusLSB(:,2)','driveOn'};
for i=1:3
    y=65+85*i;put('LookupNDDirect',names{i},[130 y 235 y+42], ...
        'NumberOfTableDimensions','1','Table',values{i});wire('Tick',1,names{i},1);
end
put('Mux','XY',[295 151 301 279],'Inputs','2');
wire('Raw X',1,'XY',1);wire('Raw Y',1,'XY',2);
% 严格匹配 MATLAB 的 (u+a*e1)-e2 顺序。先舍入再作有符号饱和，残差取 w-q。
put('Sum','Add feedback',[370 192 400 232],'Inputs','++');
put('Sum','Internal w',[465 192 495 232],'Inputs','+-');
put('Rounding','Round code',[555 180 630 230],'Operator','round');
put('Saturate','Signed 12 bit',[685 180 760 230],'LowerLimit','-2048','UpperLimit','2047');
put('Sum','Residual',[678 303 708 343],'Inputs','+-');
put('Switch','Output gate',[860 185 915 245],'Criteria','u2 > Threshold','Threshold','.5');
put('Constant','Zero code',[760 253 803 280],'Value','[0 0]');
wire('XY',1,'Add feedback',1);wire('Add feedback',1,'Internal w',1);
wire('Internal w',1,'Round code',1);wire('Round code',1,'Signed 12 bit',1);
wire('Internal w',1,'Residual',1);wire('Signed 12 bit',1,'Residual',2);
wire('Signed 12 bit',1,'Output gate',1);wire('Drive window',1,'Output gate',2);wire('Zero code',1,'Output gate',3);
% 关断时各寄存器选择自身回授。第二级在有效拍读取更新前的第一级。
for i=1:2
    y=400+120*(i-1);sw=sprintf('Hold %d',i);delay=sprintf('Error z%d',i);
    put('Switch',sw,[640 y 693 y+58],'Criteria','u2 > Threshold','Threshold','.5');
    put('UnitDelay',delay,[770 y 830 y+58],'SampleTime','Ts','InitialCondition','[0 0]');
    wire('Drive window',1,sw,2);wire(sw,1,delay,1);wire(delay,1,sw,3);
end
wire('Residual',1,'Hold 1',1);wire('Error z1',1,'Hold 2',1);
put('Gain','Coefficient',[405 382 490 425],'Gain','alpha','Orientation','left');
wire('Error z1',1,'Coefficient',1);wire('Coefficient',1,'Add feedback',2);wire('Error z2',1,'Internal w',2);
put('Mux','Trace',[1010 202 1015 540],'Inputs','4');
wire('Output gate',1,'Trace',1);wire('Error z1',1,'Trace',2);wire('Error z2',1,'Trace',3);wire('Drive window',1,'Trace',4);
put('ToWorkspace','Export',[1075 347 1180 395],'VariableName','native68','SaveFormat','Array','MaxDataPoints','inf');
put('Scope','Codes XY',[1075 180 1140 235]);wire('Output gate',1,'Codes XY',1);wire('Trace',1,'Export',1);
a=Simulink.Annotation(name,'双轴 12 位 DAC    每帧前 800 拍推进误差，后 2400 拍保持状态并输出零码');
a.Position=[360 50];a.FontSize=14;
file=fullfile(folder,[name '.slx']);save_system(name,file);clear guard
load_system(file);guard=onCleanup(@()close_system(name,0)); %#ok<NASGU>
assert(isempty(find_system(name,'SFBlockType','MATLAB Function')));
blocks=find_system(name,'Type','Block');
assert(~any(ismember(get_param(blocks,'BlockType'),{'MATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
out=sim(name);z=out.native68;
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

    function put(kind,label,position,varargin)
        add_block(['built-in/' kind],[name '/' label],'Position',position,varargin{:});
    end
    function wire(from,outPort,to,inPort)
        add_line(name,sprintf('%s/%d',from,outPort),sprintf('%s/%d',to,inPort),'autorouting','on');
    end
end
