function [angle,corr_urad_s,qualified,reason,satCount,peakWord]=fixed98_navcomp(...
    az,temp,predict,baseAngle,cfg,qIn)
% #98 全定点数字导航补偿与资格校验核心（替代 Bridge/Joint + Bridge/Profile）。
% 1) 零原生 Trigonometry：采用四象限折叠 + 25 级 Q24 CORDIC 与整数倍角公式计算 cos/sin(az), cos/sin(2*az)；
% 2) 25 项 Q20 系数加权 + 精确 48 位 Q32 弧度整数累加器（零浮点漂移）；
% 3) Q16 整数资格校验与 qual92_ref 逻辑完全等价；同步输出 satCount 与 peakWord。
n=numel(az);
o=fixed95_math([]);
% 1) Q16 整数资格校验 (10 标量输入，可为标量或 Nx1 向量)
if size(qIn,1)==1, qIn=repmat(qIn,n,1); end
[qualified,reason,satQ]=qual98_int(qIn);

% 2) 25 项定点角补偿 (CORDIC + Q20 权值 + Q32 弧度累加)
azQ=o.i24(o.shift(az,-21)); % Q21 rad (覆盖 ±4 rad = ±229 deg，1 LSB = 0.48 urad，无溢出)
satAz=double(round(az(:)*2^21)<-2^23 | round(az(:)*2^21)>=2^23);
[c1,s1]=cordic_full_q22(o,azQ);
c2=o.sub(o.shift(o.mul(c1,c1),21),2^22);
s2=o.shift(o.mul(s1,c1),21);

% rise = predict - temp -> D = 0.5*rise (Q16 C)
tQ=o.i24(o.shift(temp(:),-16));
pQ=o.i24(o.shift(predict(:),-16));
dQ=o.shift(o.sub(pQ,tQ),1); % Q16
d2Q=o.shift(o.mul(dQ,dQ),16); % Q16
phQ=round(5*cfg.v92_phase*2^16); % Q16
cpQ=o.shift(o.mul(phQ,dQ),16); % Q16

basis={2^22*ones(n,1), c1, s1, c2, s2}; % Q22
terms={2^16*ones(n,1), dQ, d2Q, phQ*ones(n,1), cpQ}; % Q16
% w_k in Q16 urad/s (covers ±128 urad/s in int24)
accU=zeros(n,1); % Q16 urad/s
for i=1:5
    for j=1:5
        k=(i-1)*5+j;
        wk=round(cfg.(sprintf('v92_w%d',k))*2^16);
        bk=o.shift(o.mul(basis{j},terms{i}),22); % Q16
        tk=o.shift(o.mul(bk,wk),16); % Q16
        accU=o.add(accU,tk);
    end
end
corr_urad_s=accU/2^16;

% 累加器：Q32 rad = sum(round(accU * round(2^32 * 1e-6 / 1700 * 2^8) / 2^24))
% 1e-6/1700 * 2^32 = 2.526451350588235 -> * 2^16 = 165573.516 -> round = 165574
kRad=round(2^32*(1e-6/1700)*2^16); % 165574 (Q48 rad / (urad/s))
incQ32=o.shift(o.mul(accU,kRad),32); % accU(Q16)*kRad(Q48)>>32 = Q32 rad!
accumQ32=zeros(n,1); st=0; satAcc=zeros(n,1);
for k=1:n
    st=st+incQ32(k);
    satAcc(k)=double(abs(st)>=2^47);
    accumQ32(k)=st;
end
% baseAngle in Q25 rad (1 LSB = 0.030 urad, matches SlopesEpoch Q25; 1/v92_scale split as 1 + deltaQ22 fits signed 48-bit!)
baseQ25=round(baseAngle(:)*2^25);
corrQ25=baseQ25 - o.shift(accumQ32,7);
invDeltaQ22=round((1/cfg.v92_scale - 1)*2^22);
outQ25=o.add(corrQ25, o.shift(o.mul(corrQ25,invDeltaQ22),22));
angle=outQ25/2^25;

satCount=satQ + satAz + satAcc + double(abs(accU)>=2^23) + double(abs(outQ25)>=2^27);
peakWord=max([abs(azQ), abs(accU), round(abs(accumQ32)/2^16), round(abs(outQ25)/16)],[],2);
end

function [c,s]=cordic_full_q22(o,azQ21)
% Q21 rad -> Q24 rad 折叠至 [-pi/2, pi/2] + 25 级 CORDIC 旋转 -> Q22 (cos, sin)
a24=o.mul(azQ21,8); % Q24 rad
piQ=round(pi*2^24); hpiQ=round(0.5*pi*2^24);
hi=o.ge(a24,hpiQ+1);
lo=o.ge(-hpiQ-1,a24);
aRed=o.sel(hi,o.sub(a24,piQ),o.sel(lo,o.add(a24,piQ),a24));
flip=o.sel(hi,-1,o.sel(lo,-1,1));
x=round(2^29/prod(sqrt(1+2.^(-2*(0:24)))))*ones(size(azQ21));
y=zeros(size(azQ21));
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

function [ok,reason,sat]=qual98_int(q)
% Q16 mHz / Q24 ratio&slope 整数资格门控（与 qual92_ref 100% 逻辑一致）
S16=2^16; S24=2^24;
nom=round(q(:,1)*S16); ld=round(q(:,2)*S16); slp=round(q(:,3)*S24);
fwd=round(q(:,4)*S16); rev=round(q(:,5)*S16); sim=round(q(:,6)*S16);
lk=round(q(:,7)*S24);  chk=round(q(:,8)*S24); hld=round(q(:,9)*S16);
fr=round(q(:,10));
sat=zeros(size(nom));
v1=(fr==1);
v2=(nom==round(50*S16) | nom==round(100*S16)) & abs(ld-nom)<=round(0.05*S16);
v3=abs(fwd-rev)<=round(0.015*S16);
v4=abs(sim-ld)<=round(0.01*S16);
v5=(lk>=0) & (lk<=round(0.001*S24));
v6=(abs(chk-slp)<=round(0.00003*S24)) & (slp>=round(-0.25*S24)) & (slp<=round(-0.10*S24));
v7=(hld>=0) & (hld<=round(2.4*S16));
v8=abs(round((fwd+rev)/2)-ld)<=round(0.01*S16);
reason=double(~v1)+2*double(~v2)+4*double(~v3)+8*double(~v4)+...
       16*double(~v5)+32*double(~v6)+64*double(~v7)+128*double(~v8);
ok=double(reason==0);
end
