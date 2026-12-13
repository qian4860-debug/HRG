function a=tdm_residual_check_serial()
% 验证已交付的逐采样原生残差观测器。每个帧尾与离线矩阵投影比较，同时核对标量端口。
% 先联合、早窗过载、晚窗过载和 X 轴失配，再独立冷启动首帧。条件信息只为评分接口占位。
folder=fileparts(mfilename('fullpath'));m='hrg_tdm_residual_observer';
target=fullfile(folder,'models',[m '.slx']);
assert(~bdIsLoaded(m),'请先关闭同名模型');
prev=rng;restore=onCleanup(@()rng(prev)); %#ok<NASGU>
load_system(target);w=get_param(m,'ModelWorkspace');
obs=w.getVariable('obs'); close_system(m,0);
obs.lateMask=logical(obs.lateMask(:));
obs.condition=NaN; obs.carrier_info_fraction=NaN;
load_system(target);bl=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
types=get_param(bl,'BlockType');
assert(~any(ismember(types,{'BusCreator','BusSelector','BusAssignment','Mux','Demux','Selector','Concatenate','Reshape','MATLABFcn','MATLABSystem','S-Function'})));
feval(m,[],[],[],'compile');
widths=get_param(bl,'CompiledPortWidths');ports=0;
for j=1:numel(bl)
    w=widths{j};q=[w.Inport(:);w.Outport(:)];assert(all(q==1),bl{j});ports=ports+numel(q);
end
feval(m,[],[],[],'term');close_system(m,0);n=obs.sampleCount; rng(82);
v=randn(n,2,4)*obs.holdoutLimit/50;
v(:,1,4)=randn(n,1)*1e3*obs.holdoutLimit;
clip=false(n,4);clip(find(~obs.lateMask,1),2)=true; clip(find(obs.lateMask,1),3)=true;
names=["joint";"early clip";"late clip";"X RMS"];
cases=tdm_residual_verify_native_frames(target,obs,obs.holdoutLimit,v,clip,names,[2 1 0 1],Verbose=true);
one=tdm_residual_verify_native_frames(target,obs,obs.holdoutLimit,v(:,:,1),clip(:,1),names(1),2,Verbose=true);
a=struct('model',m,'blocks',numel(bl),'ports',ports,'samples_per_frame',n,'cases',[cases;one],'passed',true);
end
