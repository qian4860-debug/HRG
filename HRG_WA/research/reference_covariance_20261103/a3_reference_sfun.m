function a3_reference_sfun(block)
% Level-2 S函数保存13个DWork状态；Outputs不改状态，Update仅推进一次。
setup(block);
end
function setup(b)
b.NumDialogPrms=1;b.NumInputPorts=5;b.NumOutputPorts=9;
b.SetPreCompInpPortInfoToDynamic;b.SetPreCompOutPortInfoToDynamic;
% 每个实数信号一路，13 个内部状态只属于此单个参考管理器。
for j=1:5
 b.InputPort(j).Dimensions=1;b.InputPort(j).DatatypeID=0;b.InputPort(j).Complexity='Real';b.InputPort(j).DirectFeedthrough=true;
end
for j=1:9
 b.OutputPort(j).Dimensions=1;b.OutputPort(j).DatatypeID=0;b.OutputPort(j).Complexity='Real';
end
p=b.DialogPrm(1).Data;b.SampleTimes=[p.frame_decimation/p.sample_rate_Hz 0];b.SimStateCompliance='DefaultSimState';
b.RegBlockMethod('PostPropagationSetup',@post);b.RegBlockMethod('InitializeConditions',@init);
b.RegBlockMethod('Outputs',@outputs);b.RegBlockMethod('Update',@update);
end
function post(b)
b.NumDworks=1;b.Dwork(1).Name='reference_state';b.Dwork(1).Dimensions=13;
b.Dwork(1).DatatypeID=0;b.Dwork(1).Complexity='Real';b.Dwork(1).UsedAsDiscState=true;
end
function init(b),b.Dwork(1).Data=zeros(13,1);end
function outputs(b)
[~,g,p,v,n,l,s,a,e,r]=a3_reference_step(b.Dwork(1).Data,...
    b.InputPort(1).Data,b.InputPort(2).Data,b.InputPort(3).Data,b.InputPort(4).Data,b.InputPort(5).Data,b.DialogPrm(1).Data,true);
b.OutputPort(1).Data=g;b.OutputPort(2).Data=p;b.OutputPort(3).Data=v;
b.OutputPort(4).Data=n;b.OutputPort(5).Data=l;b.OutputPort(6).Data=s;
b.OutputPort(7).Data=a;b.OutputPort(8).Data=e;b.OutputPort(9).Data=r;
end
function update(b)
next=a3_reference_step(b.Dwork(1).Data,...
    b.InputPort(1).Data,b.InputPort(2).Data,b.InputPort(3).Data,b.InputPort(4).Data,b.InputPort(5).Data,b.DialogPrm(1).Data,true);
b.Dwork(1).Data=next;
end
