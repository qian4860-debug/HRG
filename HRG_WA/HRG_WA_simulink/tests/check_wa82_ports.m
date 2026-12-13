function report=check_wa82_ports(root,research,destination)
% 从磁盘打开 18 个 SLX，逐个编译，检查所有层级的数据端口、总线类型和打包块。
% 放在 HRG_WA_simulink/tests 后直接运行 check_wa82_ports。不会修改模型。
here=fileparts(mfilename('fullpath'));
if nargin<1, root=fileparts(here);end
if nargin<2, research=fullfile(fileparts(root),'research');end
if nargin<3, destination=fullfile(here,'check_wa82_ports.json');end
prev=path; done=onCleanup(@()path(prev));
run(fullfile(root,'startup.m'));
files={...
    'prl_serial_soc_20261208/hrg_def12_76_busfree.slx',...
    'prl_serial_soc_20261208/hrg_wa76_native.slx',...
    'prl_route_20261208/hrg_wa77_native.slx',...
    'reference_margin_20261209/hrg_wa78_native.slx',...
    'reference_guard_20261209/hrg_wa79_native.slx',...
    'guard_joint_rtl_20261210/hrg_wa80_native.slx',...
    'reference_event_20261212/hrg_wa81_native.slx',...
    'hrg_wa_envelope.slx','Heading/wa82_Resonator.slx',...
    'sense/wa82_SenseIQ.slx','sense/wa82_Stokes.slx',...
    'drive/wa82_Drive.slx','drive/wa82_EnergyPI.slx','drive/wa82_PLL.slx',...
    'orthogonal/wa82_QuadPI.slx','final/wa82_Navigation.slx',...
    'readout/hrg_wa82_readout.slx','hrg_wa_carrier.slx'};
report=struct('release',version('-release'),'model_count',numel(files),'passed_count',0,...
    'blocks',0,'ports',0,'non_scalar',0,'bus_ports',0,'forbidden_blocks',0,'models',struct);
for k=1:numel(files)
    if k<=7, base=research; relative=['research/' files{k}];
    else, base=root; relative=['HRG_WA_simulink/' files{k}]; end
    [~,m]=fileparts(files{k});
    fprintf('[%d/%d] %s\n',k,numel(files),m);
    try
        r=inspect(fullfile(base,files{k}),m);
        for field={'blocks','ports','non_scalar','bus_ports','forbidden_blocks'}
            key=field{1};report.(key)=report.(key)+r.(key);
        end
    catch err
        r=struct('passed',false,'error',err.identifier,'message',err.message);
        fprintf(2,'%s\n',getReport(err,'basic','hyperlinks','off'));
    end
    r.file=relative;report.models.(m)=r;
    report.passed_count=report.passed_count+double(r.passed);
end
report.passed=report.passed_count==numel(files);
fid=fopen(destination,'w','n','UTF-8');assert(fid>0,'无法写入 JSON');
clean=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
clear clean
disp(rmfield(report,'models'))
assert(report.passed,'请查看 JSON 中未通过的型号及端口');
end

function r=inspect(filename,m)
% 将编译和关闭放在不同作用域。检查报错时也要先退出编译态，再关闭临时打开的模型。
assert(~bdIsLoaded(m),'请先关闭同名模型 %s，避免把未保存的改动当作磁盘版本。',m);
load_system(filename); unload=onCleanup(@()close_system(m,0));
r=inspect_loaded(m);
end

function r=inspect_loaded(m)
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
types=get_param(blocks,'BlockType');
ban={'BusCreator','BusSelector','BusAssignment','BusToVector','Mux','Demux',...
    'Selector','Concatenate','Reshape','Assignment','StateSpace','DiscreteStateSpace',...
    'FromWorkspace','S-Function','M-S-Function','MATLABFcn','MATLABSystem','InterpretedMATLABFcn',...
    'Goto','From','VectorConcatenate','MatrixConcatenate','BusElementIn','BusElementOut'};
bad=blocks(ismember(types,ban));
bad=unique([bad(:);find_system(m,'LookUnderMasks','all','FollowLinks','on','SFBlockType','MATLAB Function')]);
r=struct('blocks',numel(blocks),'ports',0,'non_scalar',0,'bus_ports',0,...
    'forbidden_blocks',numel(bad),'offenders',{bad(:)},'passed',false);
feval(m,[],[],[],'compile');term=onCleanup(@()feval(m,[],[],[],'term'));
for k=1:numel(blocks)
    b=blocks{k};w=get_param(b,'CompiledPortWidths');
    widths=[w.Inport(:);w.Outport(:)];
    ph=get_param(b,'PortHandles');ports=[ph.Inport(:);ph.Outport(:)];
    assert(numel(ports)==numel(widths),'编译端口计数不一致 %s',b);
    r.ports=r.ports+numel(widths);
    for j=1:numel(ports)
        bus=~strcmp(get_param(ports(j),'CompiledBusType'),'NOT_BUS');
        vector=widths(j)~=1;
        r.non_scalar=r.non_scalar+vector;
        r.bus_ports=r.bus_ports+bus;
        if vector || bus
            r.offenders{end+1}=sprintf('%s %s %d width=%d bus=%d',b,...
                get_param(ports(j),'PortType'),get_param(ports(j),'PortNumber'),widths(j),bus);
        end
    end
end
r.passed=r.ports>0 && isempty(r.offenders);
end
