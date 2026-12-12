% 沿用第 80 号全层级标量端口编译审计。
function info=audit_wa81_strict(m,slxFile,nIn,nOut)
assert(~bdIsLoaded(m),'审计请先关闭第81号模型');
load_system(slxFile);
g=onCleanup(@()close_system(m,0)); %#ok<NASGU>
bl=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
btypes=get_param(bl,'BlockType');
forbidden={'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace', ...
    'BusCreator','BusSelector','BusAssignment','BusToVector', ...
    'Mux','Demux','Selector','Concatenate','DiscreteFir','VectorConcatenate','Reshape'};
badHit=intersect(unique(btypes),forbidden);
assert(isempty(badHit),'检测到禁用模块: %s',strjoin(badHit,', '));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')),'检测到 MATLAB Function!');
gains=find_system(m,'LookUnderMasks','all','BlockType','Gain');
for ii=1:numel(gains)
    assert(strcmp(get_param(gains{ii},'Multiplication'),'Element-wise(K.*u)'),'禁止矩阵增益: %s',gains{ii});
end
rootIns=find_system(m,'SearchDepth',1,'BlockType','Inport');
rootOuts=find_system(m,'SearchDepth',1,'BlockType','Outport');
assert(numel(rootIns)==nIn && numel(rootOuts)==nOut,'顶层端口数量不符');

% 编译期核验全层次每一个端口宽度严格等于 1 且无任何 Bus: 数据类型
feval(m,[],[],[],'compile');
gTerm=onCleanup(@()feval(m,[],[],[],'term')); %#ok<NASGU>
ports=0;
for ii=1:numel(bl)
    pw=get_param(bl{ii},'CompiledPortWidths');
    w=[pw.Inport(:); pw.Outport(:)];
    assert(all(w==1),'非标量连线位于 %s: %s',bl{ii},mat2str(w));
    ports=ports+numel(w);
    pt=get_param(bl{ii},'CompiledPortDataTypes');
    dt=[pt.Inport(:); pt.Outport(:)];
    assert(~any(startsWith(dt,'Bus:')),'检测到 Bus 数据类型位于 %s',bl{ii});
end
clear gTerm
clear g
info=struct('blocks_checked',numel(bl),'scalar_ports',ports, ...
    'root_scalar_inports',nIn,'root_scalar_outports',nOut, ...
    'forbidden_count',0,'matrix_gain_count',0,'non_scalar_port_count',0);
end
