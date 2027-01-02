function [angle,corr_urad_s,qualified,reason,satCount,peakWord]=fixed99_navcomp(...
    az,temp,predict,baseAngle,cfg,qIn)
% #99 全定点高裕度数字导航补偿与资格校验核心（替代 Bridge/Joint + Bridge/Profile）。
% 升级自 #98：az 量化由 Q21 (±4 rad, ±pi 处 0.35 bit) 升宽至 Q20 (±8 rad, 0.95 urad/LSB, ±pi 处裕度 >=1.35 bit)，
% 保持四象限折叠 + 25 级 Q24 CORDIC（零原生 Trigonometry）、48 位 Q32 弧度整数累加器、Q25 输出与 Q16/Q24 资格核。
n=numel(az);
o=fixed95_math([]);
if size(qIn,1)==1, qIn=repmat(qIn,n,1); end
[qualified,reason,satQ]=qual99_int(qIn);

% Q20 rad (signed int24 覆盖 ±8.0 rad，全周 ±pi 仍留 1.35 bit 裕度)
azQ=o.i24(o.shift(az,-20));
satAz=double(round(az(:)*2^20)<-2^23 | round(az(:)*2^20)>=2^23);
[c1,s1]=cordic_full_q22(o,azQ);
c2=o.sub(o.shift(o.mul(c1,c1),21),2^22);
s2=o.shift(o.mul(s1,c1),21);

tQ=o.i24(o.shift(temp(:),-16));
pQ=o.i24(o.shift(predict(:),-16));
dQ=o.shift(o.sub(pQ,tQ),1); % Q16
d2Q=o.shift(o.mul(dQ,dQ),16); % Q16
phQ=round(5*cfg.v92_phase*2^16); % Q16
cpQ=o.shift(o.mul(phQ,dQ),16); % Q16

basis={2^22*ones(n,1), c1, s1, c2, s2}; % Q22
terms={2^16*ones(n,1), dQ, d2Q, phQ*ones(n,1), cpQ}; % Q16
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

kRad=round(2^32*(1e-6/1700)*2^16); % 165574 (Q48 rad / (urad/s))
incQ32=o.shift(o.mul(accU,kRad),32); % Q32 rad
accumQ32=zeros(n,1); st=0; satAcc=zeros(n,1);
for k=1:n
    st=st+incQ32(k);
    satAcc(k)=double(abs(st)>=2^47);
    accumQ32(k)=st;
end
baseQ25=round(baseAngle(:)*2^25);
corrQ25=baseQ25 - o.shift(accumQ32,7);
invDeltaQ22=round((1/cfg.v92_scale - 1)*2^22);
outQ25=o.add(corrQ25, o.shift(o.mul(corrQ25,invDeltaQ22),22));
angle=outQ25/2^25;

satCount=satQ + satAz + satAcc + double(abs(accU)>=2^23) + double(abs(outQ25)>=2^27);
peakWord=max([abs(azQ), abs(accU), round(abs(accumQ32)/2^16), round(abs(outQ25)/16)],[],2);
end

function [c,s]=cordic_full_q22(o,azQ20)
% Q20 rad -> Q24 rad 折叠至 [-pi/2, pi/2] + 25 级 CORDIC 旋转 -> Q22 (cos, sin)
a24=o.mul(azQ20,16); % Q24 rad
piQ=round(pi*2^24); hpiQ=round(0.5*pi*2^24);
hi=o.ge(a24,hpiQ+1);
lo=o.ge(-hpiQ-1,a24);
aRed=o.sel(hi,o.sub(a24,piQ),o.sel(lo,o.add(a24,piQ),a24));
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

function [ok,reason,sat]=qual99_int(q)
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
