function T=demo86b(kind)
% 第86B号原生读出与双层共同失效防护快速复验（WA_Guard_Nav86B.slx）。
% kind: 'shared'（无W3同相抵消拦截，默认）, 'shared_with_W3', 'shared_slow_ramp_W3', 或 'nominal'。
if nargin<1,kind='shared';end
root=fileparts(mfilename('fullpath'));project=fileparts(root);
old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
for f={'Parameter','tests','fixtures','readout','AFE_ADC'},addpath(fullfile(root,f{1}));end
cache=fullfile(tempdir,'WA84c_holdout');
if ~isfile(fullfile(cache,'holdout84c_01.mat')),generate84c_holdout(project,cache,0);end
cfg=protocol84c_holdout();p=wa86b_params();n=cfg.frames;
row=2;arm=1;rep=2;
[s,t]=case84c_holdout(project,cache,row,cfg.inputArms{arm},rep);
d=load(fullfile(cache,sprintf('holdout84c_%02d.mat',row)),'df');
sensor=struct('refStrobe',s.refStrobe,'refT1',s.refT1,'df0True_mHz',d.df(:,1));
sigma=3e-6;lsb=2e-6;
[w,h]=add84_common(sensor,struct('seed',8600000+100*row+rep,'sigma_rad',sigma,'lsb_rad',lsb));
z=sqrt(2)*erfcinv(.001/(numel(h.t1)-1));sc=1000*p.fs/(2*pi*p.N);
al=sc*(sqrt(6)*z*sigma+2*lsb);alP=sc*(sqrt(410/256)*z*sigma+2*lsb);
w3Sig=zeros(n,1);w3Val=zeros(n,1);w3T1=s.refT1;w3Bud=-ones(n,1);
if ismember(string(kind),["shared_with_W3" "shared_slow_ramp_W3"])
    [w3,~]=add84_common(sensor,struct('seed',8690000+100*row+rep,'sigma_rad',4e-6,'lsb_rad',lsb));
    w3Sig=w3.common_mHz;w3Val=w3.commonValid;w3T1=w3.commonT1;
    w3Bud=sc*(sqrt(6)*z*4e-6+2*lsb)*ones(n,1);
end
w86=struct('witness',w.common_mHz,'valid',w.commonValid,'t1',w.commonT1,'budget',al*ones(n,1),...
    'budgetPhase',alP*ones(n,1),'w3',w3Sig,'w3Valid',w3Val,'w3T1',w3T1,'w3Budget',w3Bud);
a=t.arrival;j=[9;17;26;36];e=[a(j);a(j+1)];
if ~strcmp(kind,'nominal')
    for u=1:numel(j)
        I=a(j(u)):a(j(u)+1)-1;step=1.5*(-1)^u;
        s.fRef(I)=s.fRef(I)+step;
        if strcmp(kind,'shared_slow_ramp_W3')
            s.common_mHz(I)=s.common_mHz(I)+0.45*step;w86.witness(I)=w86.witness(I)+0.45*step;
        else
            s.common_mHz(I)=s.common_mHz(I)+step/2;w86.witness(I)=w86.witness(I)+step/2;
        end
    end
end
s=probe84c(s);
m='WA_Guard_Nav86B';assert(~bdIsLoaded(m));load_system(which([m '.slx']));cl=onCleanup(@()close_system(m,0)); %#ok<NASGU>
inp={s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,s.refStrobe,s.refSeq,s.refT0,s.refT1,...
    s.sourceStatus,s.common_mHz,s.commonValid,s.commonT1,s.cmCount,s.cmChallenge,s.cmResponse,...
    w86.witness,w86.valid,w86.t1,w86.budget,w86.budgetPhase,w86.w3,w86.w3Valid,w86.w3T1,w86.w3Budget};
time=(0:n-1)';ds=Simulink.SimulationData.Dataset;
for k=1:numel(inp)
    nm=get_param(find_system(m,'SearchDepth',1,'BlockType','Inport','Port',num2str(k)),'Name');
    ds=ds.addElement(timeseries(double(inp{k}(:)),time),nm{1});
end
in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(n-1));
in=in.setVariable('zThr',s.cal.zThr,'Workspace',m);in=in.setVariable('dThr',s.cal.dThr,'Workspace',m);
y=sim(in.setExternalInput(ds));
edge=double(y.yout.getElement(14).Values.Data(:));
code=double(y.yout.getElement(15).Values.Data(:));
refUse=double(y.yout.getElement(6).Values.Data(:));
reason=double(y.yout.getElement(40).Values.Data(:));
jFault=double(y.yout.getElement(41).Values.Data(:));
caut=double(y.yout.getElement(42).Values.Data(:));
T=table(e,edge(e),code(e),refUse(e),reason(e),jFault(e),caut(e),...
    'VariableNames',{'frame','edge','code','refUse','boundReason','jointFault','cautionHold'});
fprintf('WA_Guard_Nav86B [%s]: wrong=%d, safeReject=%d, badUse=%d, jointFault=%d, triReason5=%d\n',...
    kind,sum(code(e)==1),sum(edge(e)==1 & code(e)==0),sum(refUse(a(j))==1),sum(jFault(e)==1),sum(reason(e)==5));
disp(T);
end
