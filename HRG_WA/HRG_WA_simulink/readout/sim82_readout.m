function [held,ready,bias,ripple,corrAng,phiLead,refIso,boxCorrob,scResync,predMhz,...
    rate80,rate480,direction,refUse,age,accepted,srcCode,angleValid,dirValid,...
    gapLatched,anglePublished,directionPublished,lastTick,rxTick,trusted,sum425Res,sum425Slope] = ...
    sim82_readout(az,s3,phi2,fRef,refValidIn,rawAng,refStrobe,refSeq,refT0,refT1,sourceStatus,cal)
% 载入磁盘模型，按约定次序注入外部标量帧，不使用 base workspace。
% 仿真步长为 1 帧。只传入 11 路量测和同步信号，真值仅留给外部评分。
m='hrg_wa82_readout'; folder=fileparts(mfilename('fullpath'));
file=fullfile(folder,[m '.slx']);
if ~bdIsLoaded(m)
    load_system(file);
    cleanup=onCleanup(@()close_system(m,0)); %#ok<NASGU>
else
    assert(strcmpi(get_param(m,'FileName'),file) && strcmp(get_param(m,'Dirty'),'off'),...
        '请保存并关闭其他目录下或有改动的模型副本');
end
n=numel(az); t=(0:n-1)'; ds=Simulink.SimulationData.Dataset;
% Dataset 仅用于离线驱动 11 个独立顶层端口。模型中没有复合信号。
put('az4_rad',az); put('s3_norm',s3); put('phi2_rad',phi2);
put('ref_df_mHz',fRef); put('ref_valid',refValidIn); put('raw_angle_rad',rawAng);
put('ref_strobe',refStrobe); put('ref_seq',refSeq); put('ref_t0',refT0);
put('ref_t1',refT1); put('source_status',sourceStatus);
in=Simulink.SimulationInput(m);
in=in.setModelParameter('StopTime',num2str(n-1));
in=in.setVariable('zThr',cal.zThr,'Workspace',m);
in=in.setVariable('dThr',cal.dThr,'Workspace',m);
preferIQ=double(isfield(cal,'preferIQ') && cal.preferIQ==1);
in=in.setVariable('preferIQ',preferIQ,'Workspace',m);
o=sim(in.setExternalInput(ds));
assert(o.yout.numElements==27);
held=getTrace(1); ready=getTrace(2); bias=getTrace(3); ripple=getTrace(4);
corrAng=getTrace(5); phiLead=getTrace(6); refIso=getTrace(7); boxCorrob=getTrace(8);
scResync=getTrace(9); predMhz=getTrace(10); rate80=getTrace(11); rate480=getTrace(12);
direction=getTrace(13); refUse=getTrace(14); age=getTrace(15); accepted=getTrace(16);
srcCode=getTrace(17); angleValid=getTrace(18); dirValid=getTrace(19);
gapLatched=getTrace(20); anglePublished=getTrace(21); directionPublished=getTrace(22);
lastTick=getTrace(23); rxTick=getTrace(24); trusted=getTrace(25);
sum425Res=getTrace(26); sum425Slope=getTrace(27);

    function put(name,signal)
        u=double(signal(:)); assert(numel(u)==n && all(isfinite(u)));
        ds=ds.addElement(timeseries(u,t),name);
    end
    function v=getTrace(k)
        signal=o.yout.getElement(k).Values;
        assert(isequal(signal.Time,t));
        v=double(signal.Data(:));
    end
end
