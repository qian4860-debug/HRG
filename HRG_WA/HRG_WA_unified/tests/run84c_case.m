function o=run84c_case(s,p,method)
% 离线回放桥。真实频差、中心频率真值、事件时刻、标签和速度均不传入算法。
if nargin<2,p=wa84c_params();end
if nargin<3,method='matlab';end
if ~isfield(s,'common_mHz')
    s.common_mHz=zeros(size(s.az));s.commonValid=zeros(size(s.az));s.commonT1=-ones(size(s.az));
end
% 旧观测没有主动自检时用明确的退化标志。三路元数据必须同时提供。
provided=isfield(s,{'cmCount','cmChallenge','cmResponse'});
assert(all(provided)||~any(provided),'主动自检输入缺失');
if ~any(provided)
    s.cmCount=-ones(size(s.az));s.cmChallenge=zeros(size(s.az));s.cmResponse=zeros(size(s.az));
end
switch method
    case 'matlab',fn=@split84c_estimate;
    case 'native',fn=@sim84c_readout;
    otherwise,error('未知方法');
end
names=strsplit(['held ready corrAng rate80 rate480 refUse angleValid dirValid epoch anglePublished '...
    'directionPublished accepted pair edge code weak evidence margin refNow precision allowed deltaRef '...
    'independent cleanAnchor restored angleBound blank kc ks rxCode calibrated cmHealthy cmReason smallEdge innovation localDrift']);
y=cell(size(names));
[y{:}]=fn(s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,s.refStrobe,s.refSeq,s.refT0,s.refT1,...
    s.sourceStatus,s.common_mHz,s.commonValid,s.commonT1,s.cmCount,s.cmChallenge,s.cmResponse,s.cal,p);
o=cell2struct(y,names,2);
end
