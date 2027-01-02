function [res,slope,cos4,w_mHz,satCount,peakWord]=fixed99_guard_front(az4,s3,phi2,cfg)
% #99 Guard 全定点纯前馈前端核（替代 Guard/S3_sensor + Guard/Phase_425，彻底清零 Guard 全部 8 颗原生 Trigonometry）。
% 3 标量入 (az4, s3, phi2) -> 6 标量出 (res, slope, cos4, w_mHz, satCount, peakWord)：
% 1) Q20 az4 (±8 rad, ±pi 留 1.35 bit 裕度) 模 2*pi 折叠 + 25 级 Q24 CORDIC -> Q22 cos/sin(az4, 2*az4)；
% 2) Q29/Q34 定点线性拟合输出 S3 残差与灵敏度；
% 3) 复用 CORDIC 输出以恒等式 cos(az4-axis4)=cos(az4)cos(axis4)+sin(az4)sin(axis4) 生成 Q22 cos4；
% 4) phi2 逐帧 Q20 无分支整数主值卷绕 + 425 帧零浮点漂移整数滑窗求和 -> Q16 mHz。
n=numel(az4);
o=fixed95_math([]);
az4=double(az4(:)); s3=double(s3(:)); phi2=double(phi2(:));

% 1) Q20 az4 -> 模 2*pi 折叠 -> 25 级 CORDIC
azRaw=round(az4*2^20);
satAz=double(azRaw<-2^23 | azRaw>=2^23);
azQ=min(2^23-1,max(-2^23,azRaw));
[c1,s1]=cordic_mod2pi_q22(o,azQ);
c2=o.sub(o.shift(o.mul(c1,c1),21),2^22);
s2=o.shift(o.mul(s1,c1),21);

% 2) S3_sensor (Q29 res, Q34 slope)
s3Raw=round(s3*2^29);
satS3=double(s3Raw<-2^31 | s3Raw>=2^31);
s3Q=min(2^31-1,max(-2^31,s3Raw));
wN=round([cfg.wNom_1 cfg.wNom_2 cfg.wNom_3 cfg.wNom_4 cfg.wNom_5]*2^29);
wS=round([cfg.wSlp_1 cfg.wSlp_2 cfg.wSlp_3 cfg.wSlp_4 cfg.wSlp_5]*2^34);
nomQ=wN(1) + o.shift(o.mul(c1,wN(2)),22) + o.shift(o.mul(s1,wN(3)),22) ...
           + o.shift(o.mul(c2,wN(4)),22) + o.shift(o.mul(s2,wN(5)),22);
slpQ=wS(1) + o.shift(o.mul(c1,wS(2)),22) + o.shift(o.mul(s1,wS(3)),22) ...
           + o.shift(o.mul(c2,wS(4)),22) + o.shift(o.mul(s2,wS(5)),22);
res=(s3Q - nomQ)/2^29;
slope=slpQ/2^34;

% 3) Phase_425 cos4 恒等式 + Q20 无分支主值卷绕 + 425 帧零漂移整数滑窗
cosAxQ=round(cos(cfg.axis4)*2^22);
sinAxQ=round(sin(cfg.axis4)*2^22);
cos4Q=o.shift(o.add(o.mul(c1,cosAxQ),o.mul(s1,sinAxQ)),22);
cos4=cos4Q/2^22;

phiRaw=round(phi2*2^20);
satPhi=double(phiRaw<-2^31 | phiRaw>=2^31);
phiQ=min(2^31-1,max(-2^31,phiRaw));
twoPi20=round(2*pi*2^20);
kMHzQ16=round((1700e3/(2*pi*425))*2^16);
buf=zeros(425,1); ptr=1; winQ=0; prevPhi=0;
w_mHz=zeros(n,1); satW=zeros(n,1); wPk=zeros(n,1);
for k=1:n
    dRaw=phiQ(k)-prevPhi;
    prevPhi=phiQ(k);
    kWr=round(dRaw/twoPi20);
    stQ=dRaw - kWr*twoPi20;
    expSt=buf(ptr); buf(ptr)=stQ; ptr=ptr+1; if ptr>425, ptr=1; end
    winQ=winQ + stQ - expSt;
    wQ16=round(round(winQ/16)*kMHzQ16/2^16);
    satW(k)=double(abs(winQ)>=2^31 | abs(wQ16)>=2^31);
    wQ16c=min(2^31-1,max(-2^31,wQ16));
    w_mHz(k)=wQ16c/2^16;
    wPk(k)=round(abs(wQ16c)/256);
end

satCount=satAz + satS3 + satPhi + satW;
peakWord=max([abs(azQ), round(abs(s3Q)/256), round(abs(phiQ)/256), wPk],[],2);
end

function [c,s]=cordic_mod2pi_q22(o,azQ20)
a24=o.mul(azQ20,16);
twoPiQ=round(2*pi*2^24);
piQ=round(pi*2^24); hpiQ=round(0.5*pi*2^24);
aWr=o.sub(a24,o.mul(round(a24/twoPiQ),twoPiQ));
hi=o.ge(aWr,hpiQ+1);
lo=o.ge(-hpiQ-1,aWr);
aRed=o.sel(hi,o.sub(aWr,piQ),o.sel(lo,o.add(aWr,piQ),aWr));
flip=o.sel(hi,-1,o.sel(lo,-1,1));
x=round(2^29/prod(sqrt(1+2.^(-2*(0:24)))))*ones(size(azQ20));
y=zeros(size(azQ20));
a=aRed;
for k=0:24
    d=o.sel(o.ge(a,0),1,-1);
    u=o.sub(x,o.mul(d,o.shift(y,k)));
    y=o.add(y,o.mul(d,o.shift(x,k)));
    x=u;
    a=o.sub(a,o.mul(d,round(atan(2^-k)*2^24)));
end
c=o.mul(flip,o.shift(x,7));
s=o.mul(flip,o.shift(y,7));
end
