function wl82_algorithms(block)
% Discrete Level-2 library S-function. Numeric DWork holds all algorithm state.
setup(block);
end
function setup(b)
% 每个物理量接独立标量端口。DWork 是估计器私有状态，不作为外部接口。
b.NumDialogPrms=1;b.NumInputPorts=11;b.NumOutputPorts=35;
for k=1:11,b.InputPort(k).Dimensions=1;b.InputPort(k).DirectFeedthrough=true;end
for k=1:35,b.OutputPort(k).Dimensions=1;end
b.SampleTimes=[b.DialogPrm(1).Data.head.Ts 0];b.SimStateCompliance='DefaultSimState';
b.RegBlockMethod('PostPropagationSetup',@post);b.RegBlockMethod('InitializeConditions',@init);
b.RegBlockMethod('Outputs',@outputs);b.RegBlockMethod('Update',@update);
end
function post(b)
c=b.DialogPrm(1).Data;s=wl_algorithm_init(c);[v,schema]=pack(s);
set_param(b.BlockHandle,'UserData',struct('template',s,'schema',{schema}));
b.NumDworks=1;b.Dwork(1).Name='AlgorithmState';b.Dwork(1).Dimensions=numel(v);
b.Dwork(1).DatatypeID=0;b.Dwork(1).Complexity='Real';b.Dwork(1).UsedAsDiscState=true;
end
function init(b)
s=wl_algorithm_init(b.DialogPrm(1).Data);[v,~]=pack(s);b.Dwork(1).Data=v;
end
function [s,y]=advance(b)
c=b.DialogPrm(1).Data;meta=get_param(b.BlockHandle,'UserData');s=meta.template;schema=meta.schema;v=b.Dwork(1).Data;
for k=1:numel(schema)
 f=schema{k};n=numel(s.(f));s.(f)=reshape(v(1:n),size(s.(f)));v(1:n)=[];
end
[s,y]=wl82_algorithm_tick(b.CurrentTime,b.InputPort(1).Data,b.InputPort(2).Data,...
 b.InputPort(3).Data,b.InputPort(4).Data,b.InputPort(5).Data,b.InputPort(6).Data,...
 b.InputPort(7).Data,b.InputPort(8).Data,b.InputPort(9).Data,b.InputPort(10).Data,...
 s,c,b.InputPort(11).Data);
end
function outputs(b)
[~,y]=advance(b);for j=1:35,b.OutputPort(j).Data=y(j);end
end
function update(b)
[s,~]=advance(b);[v,~]=pack(s);b.Dwork(1).Data=v;
end
function [v,names]=pack(s)
names=fieldnames(s);names=names(cellfun(@(f)isnumeric(s.(f))||islogical(s.(f)),names));
v=[];for k=1:numel(names),v=[v;double(s.(names{k})(:))];end %#ok<AGROW>
end
