function [y,o]=control95_kernel(g,p,x)
% 帧控制器共用整数表达式，计算能量、正交和相位预测，输出 Q24 驱动电压。
% #95A fixed M2 controller. Integer operator specification and graph lowering.
% I,Q Q22; energy Q44; atan Q24 rad; LP Q30; command Q24 V.
% No input-dependent phase reference. No native transcendental blocks.
o=fixed95_math(g);names={'Ix','Iy','Qx','Qy'};q=cell(1,4);
if o.graph(),g.input(names);end
for j=1:4
    if o.graph(),z=names{j};else,z=x(:,j);end
    q{j}=o.i24(o.shift(z,-22));
end
a=q{1};b=q{2};c=q{3};d=q{4};
xx=o.mul(a,a);yy=o.mul(b,b);uu=o.mul(c,c);vv=o.mul(d,d);
e=o.add(o.add(xx,yy),o.add(uu,vv));
re=o.sub(o.add(xx,yy),o.add(uu,vv));im=o.mul(2,o.add(o.mul(a,c),o.mul(b,d)));
R=o.sub(o.add(xx,uu),o.add(yy,vv));S=o.mul(2,o.add(o.mul(a,b),o.mul(c,d)));
orth=o.mul(2,o.sub(o.mul(a,d),o.mul(b,c)));
if o.graph()
    g.sub('Angle4_CORDIC',@phaseGraph);g.link('Angle4_CORDIC',R,S);
    g.sub('Phase2_CORDIC',@phaseGraph);g.link('Phase2_CORDIC',re,im);
    az='Angle4_CORDIC';phi='Phase2_CORDIC';
    g.sub('Magnitude',@sqrtGraph);g.link('Magnitude',e);amp='Magnitude';
    g.sub('PRL',@loopGraph);g.link('PRL',phi);
    advance='PRL';g.sub('Rotate',@trigGraph);g.link('Rotate',advance);
    cs='Rotate/1';sn='Rotate/2';
else
    az=phase(o,R,S);phi=phase(o,re,im);amp=floor(sqrt(e));
    assert(all(amp<2^23 & amp.^2<=e & (amp+1).^2>e));
    prev=[0;phi(1:end-1)];z=phi-prev;
    w=z-2*round(pi*2^24)*sign(z).*(abs(z)>round(pi*2^24));
    lp=zeros(size(w));state=0;
    for n=1:numel(w),state=state+round((64*w(n)-state)/64);lp(n)=state;end
    advance=o.shift(o.mul(lp,round(p.prl*2^18)),24);
    [cs,sn]=trig(o,advance);
end
den=o.clip(amp,round(.001*2^22),2^23-1);
force=o.add(round(pi*p.f0/p.Q*2^19),o.shift(o.mul(p.agc,o.sub(2^22,amp)),3));
cap=o.clip(force,-round(p.capture*2^19),round(p.capture*2^19));
% Divide twice with explicit intermediate rounding to avoid a 66 bit product.
norm=o.clip(o.div(o.mul(o.div(orth,den),2^22),den),-2^22,2^22);
damp=o.shift(o.mul(norm,round(p.quad*2^18)),21);
F=cell(1,4);for j=1:4
    radial=o.div(o.mul(cap,q{j}),den);
    lateral=o.shift(o.mul(damp,q{5-j}),22);
    if j==1||j==4,F{j}=o.sub(radial,lateral);else,F{j}=o.add(radial,lateral);end
end
gain=-4*pi*p.f0*p.q0/(p.b*p.driveGain*.25);kick=[p.seedX p.seedY 0 0];
cmd=cell(1,4);on=o.ge(amp,ceil(.0005*2^22));
for j=1:4
    direct=o.mul(F{j},cs);cross=o.mul(F{mod(j+1,4)+1},sn);
    if j<=2,v=o.sub(direct,cross);else,v=o.add(direct,cross);end
    mode=o.sel(on,o.shift(v,22),round(kick(j)*2^19));
    cmd{j}=o.i24(o.shift(o.mul(mode,round(gain*2^24)),19));
end
words=[cmd {o.i24(o.shift(e,22)),norm,az,phi,advance}];
frac=[24 24 24 24 22 22 24 24 24];
for j=1:9,words{j}=o.mul(words{j},2^-frac(j));end
if o.graph()
    g.output({'cmdIx','cmdIy','cmdQx','cmdQy','E','S3','angle4','phase2','lead_rad'},words);
    y=[];
else
    y=[words{:}];
end
end
function phaseGraph(g)
g.input({'X','Y'});o=fixed95_math(g);g.output({'radQ24'},{phase(o,'X','Y')});
end
function a=phase(o,x,y)
% shift preserves 29 fractional bits in the tensor. Zero convention atan2(0,0)=0.
i=o.shift(x,15);q=o.shift(y,15);z=fixed95_phase(o,i,q);
a=o.sel(o.ge(o.add(o.absInt(i),o.absInt(q)),1),z,0);
end
function sqrtGraph(g)
g.input({'E44'});o=fixed95_math(g);a=0;
for j=22:-1:0
    if j==22,t=g.constant('TopBit',2^22);else,t=o.add(a,2^j);end
    a=o.sel(o.ge('E44',o.mul(t,t)),t,a);
end
g.output({'ampQ22'},{a});
end
function loopGraph(g)
g.input({'phaseQ24'});o=fixed95_math(g);T=1/1700;
g.delay('Prior',T);g.wire('phaseQ24','Prior');z=o.sub('phaseQ24','Prior');p=round(pi*2^24);
w=o.sel(o.ge(z,p+1),o.sub(z,2*p),o.sel(o.ge(-p-1,z),o.add(z,2*p),z));
g.delay('State',T);y=o.add('State',o.shift(o.sub(o.mul(w,64),'State'),6));g.wire(y,'State');
g.block('Constant','Lead','Value','round(prlLead*2^18)');
g.output({'predictQ24'},{o.shift(o.mul(y,'Lead'),24)});
end
function trigGraph(g)
g.input({'Angle'});o=fixed95_math(g);[c,s]=trig(o,'Angle');g.output({'CosQ22','SinQ22'},{c,s});
end
function [c,s]=trig(o,a)
% |lead| <= .25*pi. constants computed only while building the model.
x=round(2^29/prod(sqrt(1+2.^(-2*(0:24)))));y=0;
if o.graph(),x=o.g.constant('C0',x);y=o.g.constant('S0',0);end
for k=0:24
    d=o.sel(o.ge(a,0),1,-1);
    u=o.sub(x,o.mul(d,o.shift(y,k)));
    y=o.add(y,o.mul(d,o.shift(x,k)));x=u;
    a=o.sub(a,o.mul(d,round(atan(2^-k)*2^24)));
end
c=o.shift(x,7);s=o.shift(y,7);
end
