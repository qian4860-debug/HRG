function s=retime81(s,lags)
% 对准点回放的每一份报文独立加非负传输时延。lags 是以帧为单位的列向量。
% 只改变到达时刻。原始频差、有效位和报文头一起保持到下一份报文之前。
% 机电输入、链路状态、采样区间的时间戳均保持原样。此处不模拟丢包或乱序。
tx=find(s.refStrobe==1);
n=numel(s.refStrobe);
validateattributes(lags,{'numeric'},{'column','numel',numel(tx),'finite','real','integer','nonnegative'});
lags=double(lags);
assert(~isempty(tx) && tx(1)>1 && isequal(tx-1,s.refT1(tx)), ...
    '输入应为带占位段、按右端点准时到达的回放。');
rx=tx+lags;
assert(all(diff(rx)>0) && rx(end)<=n,'此夹具要求报文严格有序且到达在记录内。');
idx=repelem([1;tx],diff([1;rx;n+1]));
for field=["fRef","refValidIn","refSeq","refT0","refT1"]
    s.(field)=s.(field)(idx);
end
s.refStrobe(:)=0; s.refStrobe(rx)=1;
s.lags=lags;
if all(lags==lags(1)), s.delay=lags(1); else, s.delay=NaN; end
end
