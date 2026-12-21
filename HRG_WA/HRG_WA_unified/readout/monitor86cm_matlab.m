function q=monitor86cm_matlab(positive,negative,witness,cmd,header,useWitness,witnessWindow)
% 独立判据。无真值或注入选择输入。仅在采集拍使用 valid、reason。
if nargin<6,useWitness=true;end
if nargin<7,witnessWindow=.08;end
assert(isscalar(witnessWindow) && isfinite(witnessWindow) && witnessWindow>0);
q.cm=(positive(:)+negative(:))*.5;
q.pilotError=(positive(:)-negative(:))*.5-cmd(:);
q.witnessError=q.cm-witness(:);
r=zeros(size(q.cm));k=find(header(:)==1);
if useWitness,r(~(abs(q.witnessError)<=witnessWindow))=2;end
r(~(abs(q.pilotError)<=.0018))=1;
q.reason=zeros(size(r));q.reason(k)=r(k);
old=k(1:end-1);next=k(2:end);
q.reason(next(r(old)~=0 & r(next)==0))=3;
q.valid=double(q.reason==0);
end
