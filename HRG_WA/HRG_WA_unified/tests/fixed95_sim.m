function y=fixed95_sim(m,fs,x,settings)
% 外部标量按时钟送入独立子图并依次读出各输出。
% Hold scalar input words stable 0.1 tick before each rising edge.
if nargin<4,settings=struct;end
n=size(x,1);t=(0:n-1)'/fs; tap=t; tap(2:end)=tap(2:end)-.1/fs;
ds=Simulink.SimulationData.Dataset;
for k=1:size(x,2)
    ds=ds.addElement(timeseries([x(:,k);x(end,k)],[tap;t(end)+1/fs]));
end
in=Simulink.SimulationInput(m);
in=in.setExternalInput(ds);
in=in.setModelParameter('StopTime',num2str(t(end),17));
for name=fieldnames(settings)'
    in=in.setVariable(name{1},settings.(name{1}),'Workspace',m);
end
a=sim(in);
y=zeros(n,a.yout.numElements);
for k=1:size(y,2), y(:,k)=double(a.yout.getElement(k).Values.Data(:)); end
assert(all(isfinite(y),'all'));
end
