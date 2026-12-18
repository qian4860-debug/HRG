function s=probe84c(s,origin)
% 合成独立采样计数与自检回读。先运行 add84_common，后运行本函数，最后才施加数据链路错误。
% 自检假定同一个共模测量分支分成未加激励和加激励的两路，第二路独立量化。
% 激励与响应均为 mHz。采样计数单位为帧，使用与主时钟同拍复位的独立计数器。
% 此处合成的是链路自检激励，不能发现分叉前模拟端共同失效，不构成硬件自检证明。
if nargin<2,origin=212;end
n=numel(s.refStrobe); t=(0:n-1)';assert(numel(s.common_mHz)==n);
s.cmCount=-ones(n,1);s.cmChallenge=zeros(n,1);s.cmResponse=zeros(n,1);
% 独立计数与命令由采集时间产生，不使用 refT1、参考频差或预置事件标签。
counter=cumsum(ones(n,1))-1;k=(origin+425:425:n-1)';
% 16 级序列轮转，激励相邻正负交替。固定序列用于时序验证，不能作为认证。
q=(0:numel(k)-1)';pilot=(-1).^q.*(.08+.012*mod(floor(q/2),8));
lsb=2e-6*1700e3/(2*pi*425);
edges=find(s.refStrobe(:));ends=[edges(2:end)-1;n];
for i=1:numel(edges)
    a=edges(i);j=find(k<=t(a),1,'last');if isempty(j),continue;end
    slots=a:ends(i);s.cmCount(slots)=counter(k(j)+1);
    s.cmChallenge(slots)=pilot(j);
    s.cmResponse(slots)=lsb*round((s.common_mHz(a)+pilot(j))/lsb);
end
end
