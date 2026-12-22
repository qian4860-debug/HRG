function result=review85d(folder)
% 快速复核第85D号归档证据（分时量化机理 + 闭环一阶全通 + 全温全Q恢复发布 + 原生三模式核对）。
if nargin<1,folder=fullfile(fileparts(mfilename('fullpath')),'tests');end
get=@(n)jsondecode(fileread(fullfile(folder,[n '.json'])));
tab=@(n)readtable(fullfile(folder,[n '.csv']));

A=get('strictAll86b');
assert(A.count>=50 && A.forbidden+A.matrix_gains+A.non_scalar==0,'严格零总线审计未通过');
models={A.models.name};
assert(all(ismember({'FastDAC_DEF12_Gated','WA85D_Continuous','WA85D_TDM_NonMux','WA85D_TDM_Mux',...
    'WA85D_Nav_Continuous','WA85D_Nav_TDM_NonMux','WA85D_Nav_TDM_Mux'},models)),'缺少 85D 原生模型');

Q=get('quant85d_summary');
assert(all([Q.carrierMatch.maxAbsDiff]<1e-8),'WA85D 载波无噪对拍未通过');
assert(Q.improvement_7urad_5seed>2.5 && Q.dacOnlyIsolation_7urad>10,'槽门控带通 EF 机理改善未达标');

F=get('fit85d');
assert(numel(F)==3 && all([F.gain]>0.95 & [F.gain]<1.05));

S=get('summary85d');
L=S.linked;T=tab('cases85d_tq');P=tab('pairs85d');
assert(L.runs==60 && L.totalFrames==60*3401 && L.discreteDifferences==0 && L.navMaxErr<1e-7);
statT=T(strcmp(T.group,'holdout_static'),:);
pairT=T(strcmp(T.group,'holdout_pair'),:);
faultT=T(strcmp(T.group,'holdout_fault'),:);
assert(max(T.clAP_maxErr_deg)<0.05,'全温闭环全通残相超 0.05 deg');
assert(all(statT.published==1700) && sum(statT.("false"))==0,'全温全Q老化发布恢复或零误报未通过');
assert(sum(pairT.wrong)==0 && sum(T.under)==0,'双向速度反转或动态上界欠覆盖');
assert(all(faultT.badDuring>0) && all(faultT.duringFaultUsable==0) && sum(faultT.("false"))==0);

result=struct('strictModels',A.count,'linkedFrames',L.totalFrames,...
    'slotGate7uradGain_x',Q.improvement_7urad_5seed,'dacOnlyIsolation_x',Q.dacOnlyIsolation_7urad,...
    'worstClAP_deg',max(T.clAP_maxErr_deg),...
    'worstStaticHoldout_urad_s',max(abs(statT.corrRate_urad_s)),...
    'minStaticPublished',min(statT.published),...
    'worstPairScale_pct',max(abs(P.corrScaleErr_pct)),...
    'staticFalse',sum(statT.("false")),'pairWrong',sum(pairT.wrong));
disp(result);
end
