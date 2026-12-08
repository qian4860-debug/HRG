function timing77_native(project,folder)
% 原生标量模型。在第76号观测与角校正链上增加可选双平滑驱动预测，冻结角纹波读出的一阶相位率。
% 端口单位及顺序不变。模型工作区 lead2=0 为原基线，1 为候选。每次回放从冷启动开始。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
prior=fullfile(project,'research','prl_serial_soc_20261208');addpath(prior,'-end');
src='hrg_wa76_native';m='hrg_wa77_native';out=fullfile(folder,[m '.slx']);
assert(~bdIsLoaded(src) && ~bdIsLoaded(m));
load_system(fullfile(prior,[src '.slx']));save_system(src,out);
if bdIsLoaded(src),close_system(src,0);end
if ~bdIsLoaded(m),load_system(out);end
g=onCleanup(@()close_system(m,0));load_system('simulink');
ws=get_param(m,'ModelWorkspace');assignin(ws,'lead2',0);
p=[m '/PRL_IIR64'];delete_line(p,'IIR_Acc/1','GainKLead/1');
set_param([p '/GainKLead'],'Position',[1100 295 1160 325]);
set_param([p '/phi_lead_rad'],'Position',[1210 303 1240 317]);
% 第二级 B[k]=B[k-1]+(A[k]-B[k-1])/64，候选只作用于前馈，输出 A+(A-B)。
pending=cell(0,2);
node('E2','Math Operations/Sum',[700 335 730 370],{'IIR_Acc','State2'},'Inputs','+-');
node('Alpha2','Math Operations/Gain',[770 335 820 365],{'E2'},'Gain','1/64');
node('Acc2','Math Operations/Sum',[860 335 890 370],{'Alpha2','State2'},'Inputs','++');
node('State2','Discrete/Unit Delay',[830 440 870 470],{'Acc2'},'InitialCondition','0','SampleTime','1');
node('Trend','Math Operations/Sum',[925 250 955 285],{'IIR_Acc','Acc2'},'Inputs','+-');
node('Select','Math Operations/Gain',[985 250 1030 280],{'Trend'},'Gain','lead2');
node('Predicted','Math Operations/Sum',[1040 290 1070 330],{'IIR_Acc','Select'},'Inputs','++');
for k=1:size(pending,1)
    add_line(p,pending{k,1},pending{k,2},'autorouting','on');
end
add_line(p,'Predicted/1','GainKLead/1','autorouting','on');
set_param(m,'Description','第77号双向频漂回放，先运行 timing77_native。工作区 lead2 默认为零，仅改变驱动相位前馈。');
save_system(m,out);clear g
load_system(out);g=onCleanup(@()close_system(m,0)); %#ok<NASGU>
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
forbid={'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace', ...
    'BusCreator','BusSelector','BusAssignment','BusToVector','Mux','Demux','Selector','Concatenate','DiscreteFir'};
assert(~any(ismember(get_param(blocks,'BlockType'),forbid)) && isempty(find_system(m,'SFBlockType','MATLAB Function')));
assert(numel(find_system(m,'SearchDepth',1,'BlockType','Inport'))==6);
assert(numel(find_system(m,'SearchDepth',1,'BlockType','Outport'))==6);
read=@(name)jsondecode(fileread(fullfile(folder,name)));
cal=jsondecode(fileread(fullfile(prior,'timing76_fit.json')));
s=read('timing77_sensor.json');score=read('timing77_score.json');
names={'az4_rad','s3_norm','phi2_rad','ref_df_mHz','ref_valid','raw_angle_rad'};
methods={'normal','gap','none'};arms={'prl64','lead2'};
% 盲角完整、缺测、无参考，及两条留出角的正负向。保持与 Python 同一套合成差相端点。
cases=[1 1 1;1 2 2;1 8 1;2 1 3;2 2 2;2 12 1];results=[];
for k=1:size(cases,1)
    mode=cases(k,1);j=cases(k,2);q=cases(k,3);
    base=sprintf('timing77_a%d',mode);meta=read([base '.json']);n=meta.frames;
    fid=fopen(fullfile(folder,[base '.bin']),'r','ieee-le');assert(fid>=0);h=onCleanup(@()fclose(fid));
    assert(fseek(fid,(j-1)*n*4*8,'bof')==0);x=fread(fid,[n 4],'double');clear h
    t=(0:n-1)';v=s.phase;ix=s.index+1;
    if q==2,v(s.missing)=nan;end
    rf=50*ones(n,1);
    for l=2:numel(ix)
        rf(ix(l):min(n,ix(l)+424))=(v(l)-v(l-1))*1700*1000/(2*pi*425);
    end
    if q==3,rf(:)=nan;end
    valid=double(isfinite(rf));rf(~valid)=0;
    raw=-(unwrap(x(:,1))-x(1,1))/(4*meta.B);
    [f,ok,b,r,a,~]=split76_estimate(x(:,1),x(:,2),x(:,3),rf,valid,raw,cal,true,1.2);
    data=[x(:,1:3) rf valid raw];ds=Simulink.SimulationData.Dataset;
    for l=1:6,ds=ds.addElement(timeseries(data(:,l),t),names{l});end
    in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(n-1));
    in=in.setVariable('lead2',mode-1,'Workspace',m);simOut=sim(in.setExternalInput(ds));
    y=zeros(n,6);
    for l=1:6,y(:,l)=double(simOut.yout.getElement(l).Values.Data(:));end
    % 第六列直接对闭环实际使用的前馈，逐轨核对 Python 发布位摘要。
    e=max(abs(y-[f ok b r a x(:,4)]),[],1);
    key=java.security.MessageDigest.getInstance('SHA-256');key.update(int8(y(:,2)));
    digest=lower(reshape(dec2hex(typecast(key.digest(),'uint8'),2)',1,[]));
    z=score.records((mode-1)*36+(j-1)*3+q);
    assert(strcmp(z.arm,arms{mode}) && strcmp(z.reference,methods{q}) && strcmp(digest,z.ready_sha256));
    disp(e);assert(e(1)<1e-9 && e(2)==0 && all(e(3:6)<[1e-12 1e-12 1e-11 1e-12]));
    results=[results;struct('mode',mode,'row',j,'reference',methods{q},'max_errors',e,'ready_sha256',digest)]; %#ok<AGROW>
end
fid=fopen(fullfile(folder,'timing77_native.json'),'w','n','UTF-8');assert(fid>=0);
h=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('frames',n*size(cases,1),'blocks',numel(blocks),'cases',results)));
disp('NATIVE77_PASS');

    function node(label,kind,pos,inputs,varargin)
        % 先放全部图元再统一连线，允许反馈状态在后面声明。
        add_block(['simulink/' kind],[p '/' label],'Position',pos,varargin{:});
        for u=1:numel(inputs)
            pending(end+1,:)={[inputs{u} '/1'],[label '/' num2str(u)]};
        end
    end
end
