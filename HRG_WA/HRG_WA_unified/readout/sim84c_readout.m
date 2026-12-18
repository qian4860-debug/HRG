function [held,ready,corrAng,rate80,rate480,refUse,...
    angleValid,dirValid,epoch,anglePublished,directionPublished,accepted,...
    pair,edge,code,weak,evidence,margin,...
    refNow,precision,allowed,deltaRef,independent,cleanAnchor,...
    restored,angleBound,blank,kc,ks,rxCode,...
    calibrated,cmHealthy,cmReason,smallEdge,innovation,localDrift] = ...
    sim84c_readout(az,s3,phi2,fRef,refValidIn,rawAng,refStrobe,refSeq,refT0,refT1,sourceStatus,cm,cv,ct,count,cmd,resp,cal,p)
% 载入磁盘模型，按约定次序注入外部标量帧，不使用 base workspace。
% 仿真步长为 1 帧。只传入 17 路量测和同步信号，真值仅留给外部评分。
if nargin<19, p=wa84c_params(); end
m='WA_Guard_Nav84C'; folder=fileparts(mfilename('fullpath'));
file=fullfile(folder,[m '.slx']);
if ~bdIsLoaded(m)
    load_system(file);
    cleanup=onCleanup(@()close_system(m,0)); %#ok<NASGU>
else
    assert(strcmpi(get_param(m,'FileName'),file) && strcmp(get_param(m,'Dirty'),'off'),...
        '请保存并关闭其他目录下或有改动的模型副本');
end
n=numel(az); t=(0:n-1)'; ds=Simulink.SimulationData.Dataset;
% Dataset 仅用于离线驱动 17 个独立顶层端口。模型中没有复合信号。
put('az4_rad',az); put('s3_norm',s3); put('phi2_rad',phi2);
put('ref_df_mHz',fRef); put('ref_valid',refValidIn); put('raw_angle_rad',rawAng);
put('ref_strobe',refStrobe); put('ref_seq',refSeq); put('ref_t0',refT0);
put('ref_t1',refT1); put('source_status',sourceStatus);
put('common_mHz',cm);put('common_valid',cv);put('common_t1',ct);
put('cm_count',count);put('cm_challenge_mHz',cmd);put('cm_response_mHz',resp);
in=Simulink.SimulationInput(m);
in=in.setModelParameter('StopTime',num2str(n-1));
in=in.setVariable('zThr',cal.zThr,'Workspace',m);
in=in.setVariable('dThr',cal.dThr,'Workspace',m);
preferIQ=double(isfield(cal,'preferIQ') && cal.preferIQ==1);
in=in.setVariable('preferIQ',preferIQ,'Workspace',m);
assert(p.fs==1700 && p.N==425 && p.maxAge==20);
in=in.setVariable('thresholdK',p.kHi,'Workspace',m);
for key=fieldnames(p)'
    in=in.setVariable(key{1},p.(key{1}),'Workspace',m);
end
o=sim(in.setExternalInput(ds));
assert(o.yout.numElements==36);
held=getTrace(1);
ready=getTrace(2);
corrAng=getTrace(3);
rate80=getTrace(4);
rate480=getTrace(5);
refUse=getTrace(6);
angleValid=getTrace(7);
dirValid=getTrace(8);
epoch=getTrace(9);
anglePublished=getTrace(10);
directionPublished=getTrace(11);
accepted=getTrace(12);
pair=getTrace(13);
edge=getTrace(14);
code=getTrace(15);
weak=getTrace(16);
evidence=getTrace(17);
margin=getTrace(18);
refNow=getTrace(19);
precision=getTrace(20);
allowed=getTrace(21);
deltaRef=getTrace(22);
independent=getTrace(23);
cleanAnchor=getTrace(24);
restored=getTrace(25);
angleBound=getTrace(26);
blank=getTrace(27);
kc=getTrace(28);
ks=getTrace(29);
rxCode=getTrace(30);
calibrated=getTrace(31);
cmHealthy=getTrace(32);cmReason=getTrace(33);smallEdge=getTrace(34);
innovation=getTrace(35);localDrift=getTrace(36);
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
