function report=challenge84c(project,b,d,out)
% 第二阶段开发波形回放，参与四抽头参数筛查，不能作为盲验。
% 标签、时间索引和预注入种子只用于合成测量及计分，不进入读出函数。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<4,out=fullfile(root,'tests');end
prior=path;back=onCleanup(@()path(prior)); %#ok<NASGU>
for f={'readout','tests','fixtures','Parameter'},addpath(fullfile(root,f{1}));end
kinds={'clean','pulse','phase','common'};p=wa84c_params();
report=struct('release',version('-release'),'sameMechanicalTracks',true,'delay',20,...
    'noiseRepetitions',16,'phaseSigma_rad',30e-6,'commonSigma_rad',11e-6);
% 被动模式与第一阶段 stress84 同源的四类等报文，包含时间戳保持正确的卡死与未标噪声。
modes={'normal','freeze','noise','stale','unlock','dither'};
for m=1:numel(modes)
    z=zeros(2,7);
    for row=1:12
        for lag=[0 20]
            for j=1:4
                s=case84_blind(project,b,row,kinds{j},lag);
                s=perturb84b(s,modes{m});t=[5737;6162;12962;13812]+lag+1;
                if j==1,t=[];end
                target=2*(j==2)-1;
                for arm=1:2
                    if arm==1,o=run84b_case(s,wa84b_params());else,o=run84c_case(s,p);end
                    a=t(1:2:end);
                    z(arm,:)=z(arm,:)+[numel(t) nnz(o.code(t)==target) nnz(o.code(t)==-target) ...
                       nnz(o.edge(t)&o.code(t)==0) nnz(~o.edge(t)) nnz(o.edge)-nnz(o.edge(t)) ...
                       nnz(o.refUse(a) & target<0)];
                end
            end
        end
    end
    for arm=1:2
        x=z(arm,:);key='v84b';if arm==2,key='v84c';end
        assert(sum(x(2:5))==x(1));
        report.(modes{m}).(key)=struct('edges',x(1),'right',x(2),'wrong',x(3),'reject',x(4),...
            'miss',x(5),'extra',x(6),'badEntryFused',x(7));
    end
    fprintf('%s errors %g -> %g\n',modes{m},z(1,3),z(2,3));
end
records=cell(16*12*4,1);i=0;
for row=1:12
    raw=load(fullfile(d,sprintf('blind84_%02d.mat',row)),'m','endpoint');
    oldNoise=draw(raw.m.phaseSeed,numel(raw.endpoint));
    for j=1:4
        s=case84_blind(project,d,row,kinds{j},20);packet=find(s.refStrobe);
        assert(numel(packet)==numel(oldNoise));
        for rep=1:16
            % 去掉既有端点误差，等幅替换为新随机相位误差。三臂保持相同报文。
            seed=951000+100*row+rep;
            v=add84_common(s,struct('seed',seed+10000));
            delta=draw(seed,numel(packet)+1)-oldNoise;
            for q=1:numel(packet)
                k=packet(q):min(numel(v.az),packet(q)+424);v.fRef(k)=v.fRef(k)+delta(q);
            end
            if j==2,matched(:,rep)=v.fRef(packet);elseif j>2,assert(isequal(v.fRef(packet),matched(:,rep)));end %#ok<AGROW>
            o=run84c_case(probe84c(v),p);ix=21+[4887 5312 12962 13812 18062 18487]';
            if j==1,ix=[];end
            want=2*(j==2)-1;
            i=i+1;r=struct('row',row,'kind',string(kinds{j}),'seed',seed,'expected',numel(ix),...
                'correct',nnz(o.code(ix)==want),'wrong',nnz(o.code(ix)==-want),...
                'reject',nnz(o.edge(ix) & o.code(ix)==0),'miss',nnz(~o.edge(ix)),...
                'extra',nnz(o.edge)-nnz(o.edge(ix)),'badFused',nnz(o.refUse(ix(1:2:end)) & want<0),...
                'endOff',~o.angleValid(end),'alarm',nnz(o.cmReason));
            for q=1:3
                if j==1,t=[];else,t=ix(2*q-1:2*q);end
                r.(['right' num2str(q)])=nnz(o.code(t)==want);
            end
            records{i}=r;
        end
    end
end
T=struct2table(vertcat(records{:}));assert(all(T.correct+T.wrong+T.reject+T.miss==T.expected));
for f=string(T.Properties.VariableNames(4:end)),report.resampled.(f)=sum(T.(f));end
report.resampled.runs=height(T);report.resampled.cleanTriggers=sum(T.extra(T.kind=="clean"));
report.resampled.cleanPackets=nnz(T.kind=="clean")*numel(packet);
if ~isempty(out)
    writetable(T,fullfile(out,'challenge84c.csv'),'Encoding','UTF-8');
    f=fopen(fullfile(out,'challenge84c.json'),'w');assert(f>=0);
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
end
end
function error=draw(seed,n)
% 425 帧鉴频器端点相位测量误差的前向差，mHz。
a=RandStream('mt19937ar','Seed',seed);
error=diff(30e-6*randn(a,n,1))*(1700e3/(2*pi*425));
end
