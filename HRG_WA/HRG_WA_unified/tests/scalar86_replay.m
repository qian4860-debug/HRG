function Y=scalar86_replay(m,x,fs)
% 外部标量输入口。试验台在模型之外，图内没有工作区源或打包信号。
ds=Simulink.SimulationData.Dataset;t=(0:numel(x{1})-1)'*(1/fs);
% 零阶保持的跳变置于相邻求解拍之间，避免 k/fs 与 k*(1/fs) 的末位舍入让前一拍重复。
% 离散系统在区间内无求解点。首样保持在零时刻，采样拍 k 恰读第 k 个输入。
holdTime=t;holdTime(2:end)=t(2:end)-.25/fs;
for j=1:numel(x)
    q=find_system(m,'SearchDepth',1,'BlockType','Inport','Port',num2str(j));
    ds=ds.addElement(timeseries([x{j}(:);x{j}(end)],[holdTime;t(end)+.25/fs]),get_param(q{1},'Name'));
end
in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(t(end),17));
v=sim(in.setExternalInput(ds));Y=zeros(numel(t),v.yout.numElements);
for j=1:size(Y,2),Y(:,j)=double(v.yout.getElement(j).Values.Data(:));end
end
