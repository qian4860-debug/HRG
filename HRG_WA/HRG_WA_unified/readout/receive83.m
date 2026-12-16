function [val,live,age,accepted,code,rx] = receive83(df,valid,strobe,seq,t0,t1,status,origin)
% 第83号接收器，网格起点 origin 是时钟配置。每个仿真步对应 1/1700 s，帧号从 0 起。
% 参考时钟与本地接收时钟已同域。q=1 的区间默认是 [212,637)，序号按 16 位回卷。
% 若上游时钟异步，需要在进入本模型前完成时间映射，一次原子传送一份报文。
% 两个状态分开保存。seen 防止无效报文被同序重放，stamp 仅由合法数值刷新。
n=numel(df); rx=(0:n-1)';
val=50*ones(n,1); live=false(n,1); age=-ones(n,1);
accepted=false(n,1); code=zeros(n,1);
stamp=-1; seen=-1; keep=false; cached=50;
for i=1:n
    elapsed=rx(i)-stamp;
    timed=stamp>=0 && elapsed>=445;
    keep=keep && ~timed;
    if status(i)~=1
        keep=false; code(i)=6;
    elseif strobe(i)==1
        lag=rx(i)-t1(i);
        q=(t1(i)-origin)/425;
        header=t1(i)>=origin+425 && lag>=0 && lag<=20 && t1(i)-t0(i)==425 && ...
            q==floor(q) && seq(i)==mod(q,65536) && t1(i)>seen;
        if ~header
            code(i)=4; % 格式、重复、乱序或越时，不续租、不回写
        else
            seen=t1(i);
            if valid(i)==1 && abs(df(i)-50)<=6
                stamp=t1(i); cached=df(i); keep=true;
                accepted(i)=true; code(i)=2; % 传输通过，后续仍须做数值审核
            else
                keep=false; code(i)=3;
            end
        end
    elseif timed
        code(i)=5;
    elseif keep
        code(i)=1;
    end
    if stamp>=0, age(i)=rx(i)-stamp; end
    if keep, val(i)=cached; live(i)=true; end
end
end
