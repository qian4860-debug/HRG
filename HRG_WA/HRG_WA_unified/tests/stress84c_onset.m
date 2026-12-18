function [report,T]=stress84c_onset(project,cache,dest)
% 健康检查的附加压力实验。在独立的 6 条弱角工况下，仅改变共模故障相对首个事件的时间。
% 单位为报文，偏移 0 表示首个受影响报文本拍；+1 表示回落报文才开始失效。
% 先合成完整自检信号，再分别冻结计数、回读、数据或分叉前的共同输入。
% 不读标签决定在线逻辑；离线注入位置、首尾事件评分均取独立协议。
if nargin<3,dest=fileparts(mfilename('fullpath'));end
[p,sha]=protocol84c_holdout();
offsets=[-5 -2 0 1];modes={'count','response','dataOnly','upstream'};methods={'v84b','v84c'};
report=struct('release',version('-release'),'protocolSHA256',sha,'offsets',offsets,...
    'lastOffset',3,'noiseRep',2,'modes',{modes},'conditions',6,'firstWindowOnly',true);
records=cell(6*4*4*4*2,1);n=0;
for row=1:6
    for kind=1:4
        [raw,t]=case84c_holdout(project,cache,row,p.inputArms{kind},2);
        base=probe84c(raw);
        first=find(raw.refT1(t.arrival)>p.start(row,1),1);
        entry=t.arrival(first);tail=t.arrival(first+1);
        if kind>1,assert(t.front(1)==entry && t.back(1)==tail);end
        for r=1:numel(offsets)
            affected=t.arrival(first+offsets(r):first+3);resume=t.arrival(first+4);
            slots=affected(1):resume-1;lastGood=slots(1)-1;
            for mode=1:numel(modes)
                s=base;s.common_mHz(slots)=base.common_mHz(lastGood);
                switch mode
                    case 1
                        s.cmCount(slots)=base.cmCount(lastGood);
                        s.cmResponse(slots)=base.cmResponse(lastGood);
                    case 2
                        s.cmResponse(slots)=base.cmResponse(lastGood);
                    case 3
                        % 仅数据链保持旧值。自检回读仍从当前采样得到，小残差可能低于容差。
                    case 4
                        % 分叉前失效。激励与回读都正确地作用在同一个错误测量上。
                        lsb=2e-6*p.fs_Hz*1e3/(2*pi*p.period);
                        s.cmResponse(slots)=lsb*round((s.common_mHz(slots)+s.cmChallenge(slots))/lsb);
                end
                for m=1:2
                    if m==1,o=run84b_case(s);else,o=run84c_case(s);end
                    k=[entry;tail];if kind==1,k=zeros(0,1);end
                    alarm=o.cmReason(affected)~=0;
                    detect=find(alarm,1);if isempty(detect),detect=numel(affected)+1;end
                    v=struct('method',string(methods{m}),'mode',string(modes{mode}),'row',row,...
                        'kind',string(p.inputArms{kind}),'offset',offsets(r),'faultPackets',numel(affected),...
                        'unflagged',nnz(~alarm),'leadingBlind',detect-1,'never',double(~any(alarm)),...
                        'immediate',double(alarm(1)),'resumeAlarm',double(o.cmReason(resume)~=0),...
                        'expected',numel(k),'correct',nnz(o.code(k)==t.target),'wrong',nnz(o.code(k)==-t.target),...
                        'reject',nnz(o.edge(k) & o.code(k)==0),'miss',nnz(~o.edge(k)),...
                        'faultFront',double(t.target==-1),'badFirstFused',double(t.target==-1 && o.refUse(entry)),...
                        'entryAlarm',double(o.cmReason(entry)~=0),'tailAlarm',double(o.cmReason(tail)~=0));
                    assert(v.expected==v.correct+v.wrong+v.reject+v.miss);
                    n=n+1;records{n}=v;
                end
            end
        end
    end
end
T=struct2table(vertcat(records{:}));
for m=1:2
    for j=1:numel(modes)
        for r=1:numel(offsets)
            t=T(T.method==methods{m} & T.mode==modes{j} & T.offset==offsets(r),:);
            a=struct('offset',offsets(r),'replays',height(t));
            for f=T.Properties.VariableNames(6:end),a.(f{1})=sum(t.(f{1}));end
            assert(a.expected==36 && a.faultFront==12 && a.replays==24);
            report.(methods{m}).(modes{j})(r)=a;
        end
    end
end
if ~isempty(dest)
    if ~isfolder(dest),mkdir(dest);end
    writetable(T,fullfile(dest,'holdout84c_onset.csv'),'Encoding','UTF-8');
    fd=fopen(fullfile(dest,'holdout84c_onset.json'),'w','n','UTF-8');assert(fd>=0);
    guard=onCleanup(@()fclose(fd));
    fprintf(fd,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end
