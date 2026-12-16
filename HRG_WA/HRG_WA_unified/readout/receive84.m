function [val,live,age,accepted,code,rx,event]=receive84(df,valid,strobe,seq,t0,t1,status,origin,minSplit,maxSplit,qBase)
% 第84号同域接收器。每帧输入频差 mHz、有效位、到达脉冲、16位序号、区间端点和源状态。
% 物理区间为 [t0,t1)，1帧=1/1700 s。即使没有报文，本地网格也每425帧前进。
% 输出顺序兼容第83号，另加 event 表示本拍消费合法报头。accepted 只保证传输与量程。
% qBase 只供回卷单测预置已过的完整窗口数。正常运行从零开始，不接受报文修正本地时间。
if nargin<8,origin=212;end
if nargin<9,minSplit=0;end
if nargin<10,maxSplit=60;end
if nargin<11,qBase=0;end
assert(isscalar(origin) && isfinite(origin) && origin>=0 && origin==fix(origin));
assert(isscalar(qBase) && qBase>=0 && qBase<=65535 && qBase==fix(qBase));
assert(isscalar(minSplit) && isscalar(maxSplit) && isfinite(minSplit) && isfinite(maxSplit) && minSplit<=maxSplit);
n=numel(df);assert(all(cellfun(@numel,{valid,strobe,seq,t0,t1,status})==n));
tick0=qBase*425; rx=tick0+(0:n-1)';
val=50*ones(n,1); live=false(n,1); age=-ones(n,1);
accepted=false(n,1); code=zeros(n,1); event=false(n,1);
% right 始终是最近一个完整区间的右端点，未到首窗结束时由 started 门控。
right=tick0+origin; q=qBase; started=false;
stamp=-1; seen=-1; keep=false; cached=50;
for i=1:n
    tick=rx(i);
    if tick==right+425
        right=tick; started=true;
        if q==65535,q=0;else,q=q+1;end
    end
    % 只有先前仍有效且刚过期的租约可触发一次超时。无效包与断流都会注销租约。
    expired=keep && tick-stamp>=445;
    keep=keep && ~expired;
    if status(i)~=1
        keep=false; code(i)=6;
    elseif strobe(i)==1
        header=started && tick-right<=20 && t1(i)==right && t0(i)==right-425 && ...
            seq(i)==q && right>seen;
        if ~header
            code(i)=4; % 重复、乱序、迟到或格式错误，不能更新任一时间戳
        else
            seen=right; event(i)=true;
            if valid(i)==1 && df(i)>=minSplit && df(i)<=maxSplit
                stamp=right; cached=df(i); keep=true;
                accepted(i)=true; code(i)=2; % 到期同拍有新包时优先接收
            else
                keep=false; code(i)=3; % 消费序号但不保存无效载荷
            end
        end
    elseif expired
        code(i)=5;
    elseif keep
        code(i)=1;
    end
    if stamp>=0,age(i)=tick-stamp;end % 最近一次有效接收的测量龄，失效时只供诊断
    if keep,val(i)=cached;live(i)=true;end
end
end
