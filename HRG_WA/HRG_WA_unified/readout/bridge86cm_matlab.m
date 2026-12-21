function q=bridge86cm_matlab(common,witness,header,useWitness,mode,witnessWindow)
% 频率单位 mHz，header 为零时延采集脉冲。故障模拟仅改变被测量，不送判据。
if nargin<4,useWitness=true;end
if nargin<5,mode=0;end
if nargin<6,witnessWindow=.08;end
x=common(:);n=numel(x);count=(0:n-1)';header=header(:);
assert(numel(witness)==n && numel(header)==n && ismember(mode,0:2));
if mode==2,x=freeze(x,count);end
cmd=pilot86cm_code(header);
plus=.001*round(1000*(x+cmd));minus=.001*round(1000*(x-cmd));
if mode==1,plus=freeze(plus,count);minus=freeze(minus,count);end
q=monitor86cm_matlab(plus,minus,witness,cmd,header,useWitness,witnessWindow);
q.cmd=cmd;q.count=count;q.response=plus;
end

function x=freeze(x,count)
f=count>=1360 & count<2720;
if any(f),x(f)=x(1360);end
end
