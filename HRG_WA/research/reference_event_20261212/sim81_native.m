function Y=sim81_native(s,epoch)
% 载入磁盘模型，按约定次序注入外部标量帧，不使用 base workspace。
% 仿真步长为 1 帧。只传入 11 路量测和同步信号，真值仅留给外部评分。
m='hrg_wa81_native'; folder=fileparts(mfilename('fullpath'));
file=fullfile(folder,[m '.slx']);
if ~bdIsLoaded(m)
    load_system(file);
    cleanup=onCleanup(@()close_system(m,0)); %#ok<NASGU>
else
    assert(strcmpi(get_param(m,'FileName'),file) && strcmp(get_param(m,'Dirty'),'off'),...
        '请保存并关闭其他目录下或有改动的模型副本');
end
names={'az4_rad','s3_norm','phi2_rad','ref_df_mHz','ref_valid','raw_angle_rad',...
    'ref_strobe','ref_seq','ref_t0','ref_t1','source_status'};
signals={s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,s.refStrobe,...
    s.refSeq,s.refT0,s.refT1,s.sourceStatus};
n=numel(s.az); t=(0:n-1)';
ds=Simulink.SimulationData.Dataset;
for k=1:numel(names)
    data=double(signals{k}(:)); assert(numel(data)==n && all(isfinite(data)));
    ds=ds.addElement(timeseries(data,t),names{k});
end
in=Simulink.SimulationInput(m);
if nargin>1
    % 仅用于回卷试验。复位本地接收计数器到指定整周期，端点也须同步平移。
    validateattributes(epoch,{'double'},{'scalar','integer','nonnegative'});
    assert(mod(epoch,425)==0);
    in=in.setBlockParameter([m '/Packet_Receiver_81/tick'],'InitialCondition',num2str(epoch,17));
end
in=in.setModelParameter('StopTime',num2str(n-1));
in=in.setVariable('zThr',s.cal.zThr,'Workspace',m);
in=in.setVariable('dThr',s.cal.dThr,'Workspace',m);
preferIQ=double(isfield(s.cal,'preferIQ') && s.cal.preferIQ==1);
in=in.setVariable('preferIQ',preferIQ,'Workspace',m);
o=sim(in.setExternalInput(ds));
Y=zeros(n,25); assert(o.yout.numElements==size(Y,2));
for i=1:size(Y,2)
    v=o.yout.getElement(i).Values; assert(isequal(v.Time,t));
    Y(:,i)=double(v.Data(:));
end
end
