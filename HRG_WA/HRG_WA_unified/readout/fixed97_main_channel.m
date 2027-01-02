function [df,tau,ok,sat,peak]=fixed97_main_channel(o,p,id,i1,q1,i2,q2,dt)
% #97 偶次防互调双音 (h1=6, h2=12 -> 40.8/81.6 kHz) 消时延两步牛顿极点反演内核。
% 消时延残差 4*(d2 - 2*d1)，彻底免除 5/9 质数倍乘，保留 Q24 相位与 int24 充裕裕度。
% 同步在 Simulink/MATLAB 双模式下跟踪内部 int24 饱和计数与寄存器绝对峰值。
fc=p.(['fc' id '0']); tc=p.(['tc' id]); a=2*pi*fc/p.fs; w=2*pi*p.f0/p.fs;
[z1,c1]=fixed95_poly(a,6*w);
[z2,c2]=fixed95_poly(a,12*w);
sats={}; pks={};

i1=qin(i1); q1=qin(q1); i2=qin(i2); q2=qin(q2);
mag=o.mul(good(i1,q1),good(i2,q2));
ph1=angleQ(i1,q1,'CORDIC6');
ph2=angleQ(i2,q2,'CORDIC12');
d1=wrap(o.sub(ph1,z1)); d2=wrap(o.sub(ph2,z2));
d1=o.sel(mag,d1,0); d2=o.sel(mag,d2,0);
target=o.mul(4,o.sub(d2,o.mul(2,d1))); % Q24

dt=qi24(o.shift(dt,-16));
dr=o.shift(o.mul(dt,round(tc*2^30)),24);
R=o.add(2^22,dr);
x=o.div(o.mul(-2^22,dr),R);
c=4*(c2-2*c1);
for k=1:2
    pv=fixed95_horner(o,x,round(c*2^20));
    val=o.shift(o.mul(pv,x),18);
    dg=fixed95_horner(o,x,round((1:10).*c*2^20));
    den=o.sel(o.ge(-4096,dg),dg,-4096);
    step=o.div(o.mul(o.clip(o.sub(val,target),-2^28,2^28-1),2^18),den);
    bound=o.div(o.add(2^22,x),5);
    sgn=o.sel(o.ge(step,0),1,-1);
    step=o.sel(o.ge(o.absInt(step),bound),o.mul(sgn,bound),step);
    x=o.clip(o.sub(x,step),-2^21,2^21);
end

dx=o.add(o.add(x,dr),o.shift(o.mul(x,dr),22));
ok=o.mul(mag,o.ge(floor(0.1*2^22),o.absInt(dx)));
df=qi24(o.shift(o.mul(o.sel(ok,dx,0),round(fc*2^8)),19));
phi1=o.shift(o.mul(fixed95_horner(o,x,round(c1*2^24)),x),22);
res=o.sel(ok,wrap(o.sub(d1,phi1)),0);
tau=qi24(o.shift(o.mul(res,round(-1e9/(2*pi*6*p.f0)*2^10)),25)); % Q9 ns

if o.graph()
    sat=o.g.sum(o.tag('ChSat'),repmat('+',1,numel(sats)),sats{:});
    peak=o.g.op('MinMax',o.tag('ChPk'),pks,'Function','max','Inputs',num2str(numel(pks)));
else
    sat=0; for m=1:numel(sats), sat=sat+sats{m}; end
    peak=0; for m=1:numel(pks), peak=max(peak,pks{m}); end
end

    function v=wrap(b)
        lim=round(pi*2^24); twice=round(2*pi*2^24);
        v=o.sel(o.ge(b,lim+1),o.sub(b,twice),o.sel(o.ge(-lim-1,b),o.add(b,twice),b));
    end
    function v=qi24(xv)
        if o.graph()
            lo=o.g.constant(o.tag('Lo24'),-2^23); hi=o.g.constant(o.tag('Hi24'),2^23-1);
            u=o.g.op('RelationalOperator',o.tag('U24'),{xv,lo},'Operator','<');
            ov=o.g.op('RelationalOperator',o.tag('O24'),{xv,hi},'Operator','>');
            sb=o.g.op('Logic',o.tag('S24b'),{u,ov},'Operator','OR','Inputs','2');
            sats{end+1}=o.g.op('DataTypeConversion',o.tag('S24'),{sb},'OutDataTypeStr','double');
            v=o.i24(xv);
            pks{end+1}=o.absInt(v);
        else
            sats{end+1}=double(xv<-2^23 | xv>=2^23);
            v=o.i24(xv);
            pks{end+1}=abs(v);
        end
    end
    function v=qin(xv)
        v=qi24(o.shift(xv,-23));
    end
    function v=good(i,q)
        mag2=o.add(o.mul(i,i),o.mul(q,q));
        v=o.mul(o.ge(mag2,ceil(0.02^2*2^46)),o.ge(floor(0.85^2*2^46),mag2));
    end
    function v=angleQ(i,q,name)
        if o.graph()
            o.g.sub(name,@cordic97_graph); o.g.link(name,i,q); v=name;
        else
            v=fixed95_phase(o,i,q);
        end
    end
end

function cordic97_graph(g)
g.input({'x','y'});
v=fixed95_phase(fixed95_math(g),'x','y');
g.output({'angleQ24'},{v});
end
