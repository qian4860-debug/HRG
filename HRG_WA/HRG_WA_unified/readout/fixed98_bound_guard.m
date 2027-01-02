function [U_mHz,usable,residual_mHz,reason,jointTri,w3Confirmed,satCount,peakWord]=fixed98_bound_guard(...
    cm_mHz,witness_mHz,valid,accepted,ref_t1,witnessDeltaBudget_mHz,w3_mHz,w3_valid,w3_t1,w3_budget_mHz,cmLimit)
% #98 Q16 mHz 定点三源动态共模可信上界参考（与 WA98_Fixed_BoundGuard.slx 逐拍 8 端口比特一致）。
% Q16 整数分辨率 = 1/65536 mHz (15.26 nHz)，覆盖 ±32,768 mHz (有符号 32 位)，零浮点累积漂移。
if nargin<11 || isempty(cmLimit), cmLimit=15000; end
S=2^16;
cm=double(cm_mHz(:)); wt=double(witness_mHz(:)); va=double(valid(:));
ac=double(accepted(:)); t1=double(ref_t1(:)); bd=double(witnessDeltaBudget_mHz(:));
w3=double(w3_mHz(:)); w3v=double(w3_valid(:)); w3t=double(w3_t1(:)); w3b=double(w3_budget_mHz(:));
n=numel(cm);

rangeQ=round(cmLimit*S);
budMaxQ=round(1800*S);
triMargQ=round(0.05*S);
lim32=2^31-1;

U_mHz=-ones(n,1); usable=zeros(n,1); residual_mHz=zeros(n,1);
reason=zeros(n,1); jointTri=zeros(n,1); w3Confirmed=zeros(n,1);
satCount=zeros(n,1); peakWord=zeros(n,1);

lastTime=0; lastRes12=0; lastQual=0; lastRes13=0; lastRes23=0; lastW3Qual=0;

for k=1:n
    rawCm=round(cm(k)*S); rawWt=round(wt(k)*S); rawBd=round(bd(k)*S);
    rawW3=round(w3(k)*S); rawW3b=round(w3b(k)*S);
    sIn=double(rawCm<-2^31 | rawCm>lim32) + double(rawWt<-2^31 | rawWt>lim32) + ...
        double(rawBd<-2^31 | rawBd>lim32) + double(rawW3<-2^31 | rawW3>lim32) + ...
        double(rawW3b<-2^31 | rawW3b>lim32);
    cmQ=min(lim32,max(-2^31,rawCm));
    wtQ=min(lim32,max(-2^31,rawWt));
    bdQ=min(lim32,max(-2^31,rawBd));
    w3Q=min(lim32,max(-2^31,rawW3));
    w3bQ=min(lim32,max(-2^31,rawW3b));

    pkt=(ac(k)==1);
    qual=(va(k)==1) && (abs(cmQ)<=rangeQ) && (abs(wtQ)<=rangeQ) && ...
         (bdQ>=0) && (bdQ<=budMaxQ) && (t1(k)>=0) && (t1(k)<=2^52);
    w3Good=qual && (w3v(k)==1) && (w3t(k)==t1(k)) && (abs(w3Q)<=rangeQ) && ...
           (w3bQ>=0) && (w3bQ<=budMaxQ);

    diff12=cmQ-wtQ; diff13=cmQ-w3Q; diff23=wtQ-w3Q;

    adj=(t1(k)-lastTime)==425;
    basePair=pkt && qual && adj && (lastQual==1);
    triPair=basePair && w3Good && (lastW3Qual==1);

    d12=abs(diff12-lastRes12);
    d13=abs(diff13-lastRes13);
    d23=abs(diff23-lastRes23);
    sumBud=bdQ+w3bQ+triMargQ;
    jTri=triPair && (d13>sumBud) && (d23>sumBud);
    usPair=basePair && ~jTri;
    w3Conf=triPair && ~jTri;

    upperQ=d12+bdQ;
    sOut=sIn + double(upperQ>lim32) + double(d12>lim32);

    if usPair
        U_mHz(k)=upperQ/S;
        usable(k)=1;
    else
        U_mHz(k)=-1;
        usable(k)=0;
    end
    if basePair
        residual_mHz(k)=d12/S;
    else
        residual_mHz(k)=0;
    end
    if pkt
        if usPair, reason(k)=3;
        elseif jTri, reason(k)=5;
        elseif qual, reason(k)=2;
        else, reason(k)=1;
        end
    else
        reason(k)=0;
    end
    jointTri(k)=double(jTri);
    w3Confirmed(k)=double(w3Conf);
    satCount(k)=sOut;
    if usPair
        pkU=upperQ;
    else
        pkU=0;
    end
    % Report scaled word in Q8 (divided by 256) so peakWord aligns on 24-bit scale alongside other modules,
    % while internal int32 headroom is checked directly on peakQ16.
    peakWord(k)=max([round(abs(cmQ)/256),round(abs(wtQ)/256),round(pkU/256)]);

    if pkt
        lastTime=t1(k);
        lastRes12=diff12;
        lastQual=double(qual);
        lastRes13=diff13;
        lastRes23=diff23;
        lastW3Qual=double(w3Good);
    end
end
end
