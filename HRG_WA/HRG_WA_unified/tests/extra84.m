function report=extra84(project,cache,dest)
% 第84号独立复核。使用新噪声、反向脉冲和三种宽度，不再根据本组结果调参数。
% 第三次事件面积小于触发要求，仍计入物理边沿分母。第二次的跨窗中间报文单独列出。
here=fileparts(mfilename('fullpath'));root=fileparts(here);
if nargin<1||isempty(project),project=fileparts(root);end
if nargin<2||isempty(cache),cache=fullfile(tempdir,'WA84_extra');end
if nargin<3,dest=here;end
prior=path;restore=onCleanup(@()path(prior)); %#ok<NASGU>
u=fullfile(project,'HRG_WA_unified');
for folder={'Parameter','fixtures','readout','tests'}
    path83=fullfile(u,folder{1}); path84=fullfile(root,folder{1});
    if isfolder(path83), addpath(path83);end
    if isfolder(path84), addpath(path84);end
end
p=wa84_params();assert(p.useInertia==2 && p.useCommon==1);
% 预期物理边沿编号 1 到 6，每一对先上再下。7 为第二个脉冲中间的区间差。
t=[6587;7012;12112;12962;17637;18062;12537];
tags={'alignedLead','alignedFall','partialLead','partialFall','shortLead','shortFall','middle'};
names={'refValidIn','refStrobe','refSeq','refT0','refT1','sourceStatus','fRef'};
report=struct('release',version('-release'),'profile','extra84','physicalRuns',36,'runs',96,...
    'overlapFrames',[425 279 253 158],'starts',[6162 11833 17295],'widths',[425 532 158],...
    'scoredRightEdges',t,'slots',{tags},'delays',[0 20],'targetCodes',...
    'pulse +1, phase and phase plus common -1. Every physical lead and fall scored, including small-area events.',...
    'defaultParams',p,'commonNoise_rad',11e-6,'commonLSB_rad',2e-6,...
    'notes','Middle of the partial pulse is not a physical edge. Delays share innovations.');
r=cell(96,1);n=0;
for row=1:12
    d=load(fullfile(cache,sprintf('blind84_%02d.mat',row)));m=d.m;
    assert(isequal([m.startTick m.resetTick m.shortTick],report.starts));
    assert(isequal([m.firstWidth m.resetWidth m.shortWidth],report.widths));
    assert(m.amp==1.25*(-1)^row && m.resetAmp==-1.75*sign(m.amp));
    assert(m.seed(1)==884001+100*row && m.phaseSeed==m.seed(1)+98);
    assert(m.stateCount==26 && m.frames==20400 && ~any(m.clips,'all') && all(m.valid==20400));
    assert(isequal(d.data(1:m.startTick,:,1),d.data(1:m.startTick,:,2),d.data(1:m.startTick,:,3)));
    assert(isequal(d.phases(:,2),d.phases(:,3)) && isequal(d.split(:,1),d.split(:,3)));
    assert(isequal(d.df(:,1),d.df(:,2)) && all(d.split(:,1)==50) && all(d.df(:,1)==200));
    % 真值只用于核查所需事件及面积。按端点积分独立于参考故障构造。
    means=mean(reshape(d.split(d.endpoint(1)+1:d.endpoint(end),2),425,[]),1)';
    ds=diff(means); stamp=d.endpoint(3:end);
    ideal=[m.amp;-m.amp;279*m.resetAmp/425;-253*m.resetAmp/425;...
        158*m.amp/425;-158*m.amp/425;-26*m.resetAmp/425];
    [hit,index]=ismember(t,stamp);assert(all(hit) && nnz(ds)==7 && max(abs(ds(index)-ideal))<1e-10);
    assert(all(abs(ideal(1:4))>=p.jump) && all(abs(ideal(5:7))<p.jump));
    seed=884000+100*row+61;
    md=java.security.MessageDigest.getInstance('SHA-256');
    md.update(typecast([d.data(:);d.split(:);d.df(:);d.endpoint(:);d.phases(:)],'uint8'));
    sha=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
    report.physical(row)=struct('row',row,'angle_deg',m.angle,'polarity',m.pol,'pulse_mHz',m.amp,...
        'second_mHz',m.resetAmp,'adcSeed',m.seed(1),'phaseSeed',m.phaseSeed,'cmSeed',seed,...
        'sha256',sha,'idealDelta_mHz',ideal);
    for delay=report.delays
        for kind={'clean','pulse','phase','common'}
            name=kind{1}; s=case84_blind(project,cache,row,name,delay);
            if strcmp(name,'pulse'),ref=s;
            elseif ~strcmp(name,'clean')
                for tag=names,assert(isequal(s.(tag{1}),ref.(tag{1})));end
            end
            s=add84_common(s,struct('seed',seed));
            % 排除全部标签、角速率、频差及共模真值，仅交付 14 个观测端口及静态标定。
            keep={'az','s3','phi2','rawAng','fRef','refValidIn','refStrobe','refSeq','refT0',...
                'refT1','sourceStatus','common_mHz','commonValid','commonT1','cal'};
            inputs=rmfield(s,setdiff(fieldnames(s),keep));
            o=run84_case(inputs,p,'matlab');
            ix=t+delay+1;assert(all(o.accepted(ix)));
            target=double(~strcmp(name,'clean'))*(2*double(strcmp(name,'pulse'))-1);
            a=struct('row',row,'angle_deg',s.angle,'polarity',s.pol,'kind',name,...
                'delay',delay,'target',target,'totalEdges',nnz(o.edge),...
                'otherEdges',nnz(o.edge)-nnz(o.edge(ix)));
            % 低速运动上限下按分段首帧重新对齐，避免拼接无效区间。发布质量从第3400帧计。
            valid=logical(o.angleValid); start=valid & ~[false;valid(1:end-1)];
            first=max(1,cummax((1:numel(valid))'.*start));
            err=abs(o.anglePublished-s.angleTrue+s.angleTrue(first));
            post=(1:numel(valid))'>3400; moving=post & s.rateTrue~=0;
            a.angleFrames=nnz(valid & post);a.postFrames=nnz(post);
            a.maxSegmentError_urad=max(err(valid))*1e6;a.boundMiss=nnz(valid & err>o.angleBound);
            a.epochs=max(o.epoch);a.moving=nnz(moving);
            a.reverse=nnz(moving & o.directionPublished.*s.rateTrue<0);
            a.correct=nnz(moving & o.directionPublished.*s.rateTrue>0);
            a.staticFrames=nnz(post & s.pol==0);
            a.staticBad=nnz(post & s.pol==0 & o.directionPublished~=0);
            for j=1:numel(t)
                for field={'edge','weak','independent','code','deltaRef','evidence','margin','allowed','restored'}
                    key=field{1}; a.([key num2str(j)])=double(o.(key)(ix(j)));
                end
            end
            n=n+1;r{n}=a;
        end
    end
end
T=struct2table(vertcat(r{:}));assert(height(T)==report.runs);
report.cleanTriggers=sum(T.totalEdges(T.target==0));
report.unexpectedOutsideSlots=sum(T.otherEdges(T.target~=0));
report.navigation=struct('postAngleCoverage',sum(T.angleFrames)/sum(T.postFrames),...
    'maxSegmentError_urad',max(T.maxSegmentError_urad),'boundMiss',sum(T.boundMiss),...
    'motionFrames',sum(T.moving),'correct',sum(T.correct),'reverse',sum(T.reverse),...
    'staticFrames',sum(T.staticFrames),'staticBad',sum(T.staticBad));
X=T(T.target~=0,:);
report.all=classify(X);
report.weakAngles=classify(X(X.row<=6,:));
report.strongAngles=classify(X(X.row>6,:));
for tag={'pulse','phase','common'}
    report.(tag{1})=classify(X(strcmp(X.kind,tag{1}),:));
end
if ~isempty(dest)
    if ~isfolder(dest),mkdir(dest);end
    writetable(T,fullfile(dest,'extra84_tracks.csv'),'Encoding','UTF-8');
    fd=fopen(fullfile(dest,'extra84.json'),'w','n','UTF-8');assert(fd>=0);
    closeFile=onCleanup(@()fclose(fd)); %#ok<NASGU>
    fprintf(fd,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end

function report=classify(T)
% 预期六物理边沿、四个幅值过门边沿与跨窗内部独立报数。按实测触发区分拒判与未触发。
report=struct('runs',height(T));
fields={'physical','overThresholdIdeal','lead','fall','aligned','partial','short','middle'};
sets={1:6,1:4,[1 3 5],[2 4 6],[1 2],[3 4],[5 6],7};
for k=1:numel(fields)
    x=struct('n',0,'right',0,'wrong',0,'reject',0,'untriggered',0,'phaseArmUntriggeredAllowed',0);
    for slot=sets{k}
        label=num2str(slot);
        edge=T.(['edge' label]); code=T.(['code' label]);
        x.n=x.n+height(T);x.right=x.right+nnz(code==T.target);
        x.wrong=x.wrong+nnz(code==-T.target);x.reject=x.reject+nnz(edge & code==0);
        x.untriggered=x.untriggered+nnz(~edge);
        x.phaseArmUntriggeredAllowed=x.phaseArmUntriggeredAllowed+nnz(~edge & T.(['allowed' label]) & T.target==-1);
    end
    assert(x.n==x.right+x.wrong+x.reject+x.untriggered);
    report.(fields{k})=x;
end
end
