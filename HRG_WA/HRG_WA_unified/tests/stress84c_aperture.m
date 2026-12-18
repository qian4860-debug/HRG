function [report,T]=stress84c_aperture(project,cache,dest,variant)
% 独立留出轨上的附加压力实验，不改变主盲验。保留网格时标和同一逐包投递抖动。
% 两个辅助相位流取样相对名义端点提前 U[0,A] 帧，彼此独立。仅模拟基带相位时间误差。
% 额外误差在相位量化前注入。A 小于 1 帧，只访问端点前一个采样区间，无未来泄漏。
if nargin<3,dest=fileparts(mfilename('fullpath'));end
if nargin<4,variant='both';end
if strcmp(variant,'both'),arms={'v84b','v84c'};else,arms={validatestring(variant,{'v84b','v84c'})};end
[p,sha]=protocol84c_holdout();
rep=2;advance=[0 .10 .30];
report=struct('version',version('-release'),'protocolSHA256',sha,'noiseRep',rep,'advance_frames',advance,...
    'advance_us',advance*1e6/p.fs_Hz,'scope','Additional baseband aperture stress, no carrier aperture or hardware claim.');
records=cell(12*4*numel(advance)*numel(arms),1);n=0;
for row=1:12
    d=load(fullfile(cache,sprintf('holdout84c_%02d.mat',row)),'df','split','endpoint');
    ep=d.endpoint;
    rs=RandStream('mt19937ar','Seed',3180000+row);deltaRef=rand(rs,size(ep));deltaAux=rand(rs,size(ep));
    rs=RandStream('mt19937ar','Seed',p.commonSeed+row*p.skip+rep);
    cmNoise=p.commonPhaseSigma_urad(rep)*1e-6*randn(rs,size(ep));
    for step=1:numel(advance)
        A=advance(step);
        for kind=1:4
            [s,t]=case84c_holdout(project,cache,row,p.inputArms{kind},rep);
            % 相位异常按与真实脉冲同斜率的分段相位注入，使任意同一取样时刻三臂仍等报文。
            refRate=d.split(:,1+(kind>1));cmRate=d.df(:,1+2*(kind==4));
            jitter=-A*deltaRef.*refRate(ep);
            ref=s.fRef(t.arrival)+diff(jitter)/p.period;
            cm=cumsum(cmRate)*(2*pi/(p.fs_Hz*1e3));
            phase=cm(ep)-A*deltaAux.*cmRate(ep)*(2*pi/(p.fs_Hz*1e3))+cmNoise;
            q=round(atan2(sin(phase),cos(phase))/2e-6)*2e-6;
            dq=diff(q);aux=atan2(sin(dq),cos(dq))*(p.fs_Hz*1e3/(2*pi*p.period));
            if step==1,assert(isequal(ref,s.fRef(t.arrival)) && isequal(aux,s.common_mHz(t.arrival)));end
            span=[diff(t.arrival);p.frames-t.arrival(end)+1];
            s.fRef(t.arrival(1):end)=repelem(ref,span);
            s.common_mHz(t.arrival(1):end)=repelem(aux,span);
            if kind==2,test=s;elseif kind>2
                for field={'refStrobe','refSeq','refT0','refT1','refValidIn','sourceStatus','fRef'}
                    assert(isequal(test.(field{1}),s.(field{1})));
                end
            end
            for i=1:numel(arms)
                if strcmp(arms{i},'v84b'),o=run84b_case(s);else,o=run84c_case(probe84c(s));end
                ix=[t.front;t.back];target=t.target;post=(1:p.frames)'>p.quietFrames;
                speed=sign(t.rate);moving=post & speed~=0;direction=o.directionPublished;
                v=struct('method',string(arms{i}),'row',row,'kind',string(p.inputArms{kind}),'step',step,...
                    'expected',numel(ix),'correct',nnz(o.code(ix)==target),'wrong',nnz(o.code(ix)==-target),...
                    'reject',nnz(o.edge(ix)&o.code(ix)==0),'miss',nnz(~o.edge(ix)),...
                    'faultFront',numel(t.front)*double(target==-1),'badFirstFused',nnz(o.refUse(t.front)&target==-1),...
                    'extra',nnz(o.edge)-nnz(o.edge(ix))-nnz(o.edge(t.middle)),...
                    'alarms',nnz(o.cmReason(t.arrival)),'moving',nnz(moving),'same',nnz(moving & direction==speed),...
                    'reverse',nnz(post & direction.*speed<0),'staticBad',nnz(post & t.pol==0 & direction~=0),...
                    'post',nnz(post),'angle',nnz(post & o.angleValid),'endOff',double(~o.angleValid(end)));
                assert(v.expected==v.correct+v.wrong+v.reject+v.miss);
                n=n+1;records{n}=v;
            end
        end
    end
end
T=struct2table(vertcat(records{:}));
for i=1:numel(arms)
    for step=1:numel(advance)
        tr=T(T.method==arms{i} & T.step==step,:);assert(height(tr)==48);
        a=struct('step',step);
        for f=T.Properties.VariableNames(5:end),a.(f{1})=sum(tr.(f{1}));end
        assert(a.expected==288 && a.faultFront==96);
        a.sameRate=a.same/a.moving;a.angleCoverage=a.angle/a.post;
        report.(arms{i})(step)=a;
    end
end
if ~isempty(dest)
    if ~isfolder(dest),mkdir(dest);end
    writetable(T,fullfile(dest,'holdout84c_aperture.csv'),'Encoding','UTF-8');
    fd=fopen(fullfile(dest,'holdout84c_aperture.json'),'w','n','UTF-8');assert(fd>=0);
    guard=onCleanup(@()fclose(fd));
    fprintf(fd,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end
