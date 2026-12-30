function [df,tau,ok]=fixed95_main_channel(o,p,id,i1,q1,i2,q2,dt)
% 双音消去纯时延，做两步极点反演并给出时延和有效位。
% Q23 pilot I/Q, Q16 differential temperature, Q22 relative pole.
% Integer residual after eliminating delay with 5*phi9 - 9*phi5.
fc=p.(['fc' id '0']);tc=p.(['tc' id]); a=2*pi*fc/p.fs; w=2*pi*p.f0/p.fs;
[z1,c1]=fixed95_poly(a,5*w);[z2,c2]=fixed95_poly(a,9*w);
i1=qin(i1);q1=qin(q1);i2=qin(i2);q2=qin(q2);
mag=o.mul(good(i1,q1),good(i2,q2));
ph1=angleQ(i1,q1,'CORDIC5'); ph2=angleQ(i2,q2,'CORDIC9');
d1=wrap(o.sub(ph1,z1));d2=wrap(o.sub(ph2,z2));
d1=o.sel(mag,d1,0); d2=o.sel(mag,d2,0);
target=o.sub(o.mul(5,d2),o.mul(9,d1)); % Q24
dt=o.i24(o.shift(dt,-16)); dr=o.shift(o.mul(dt,round(tc*2^30)),24);
R=o.add(2^22,dr);
x=o.div(o.mul(-2^22,dr),R);
c=5*c2-9*c1;
for k=1:2
    % Scale phase by 2^20 so folded coefficients fit signed int24.
    pv=fixed95_horner(o,x,round(c*2^20));
    val=o.shift(o.mul(pv,x),18);
    dg=fixed95_horner(o,x,round((1:10).*c*2^20));
    % Guard the divisor before the division, even for invalid input.
    den=o.sel(o.ge(-4096,dg),dg,-4096);
    step=o.div(o.mul(o.clip(o.sub(val,target),-2^28,2^28-1),2^18),den);
    bound=o.div(o.add(2^22,x),5);
    sign=o.sel(o.ge(step,0),1,-1);
    step=o.sel(o.ge(o.absInt(step),bound),o.mul(sign,bound),step);
    x=o.clip(o.sub(x,step),-2^21,2^21);
end
% Convert pole to a signed Q11-Hz offset, then filter; nominal is added only at output.
dx=o.add(o.add(x,dr),o.shift(o.mul(x,dr),22));
ok=o.mul(mag,o.ge(floor(.1*2^22),o.absInt(dx)));
df=o.i24(o.shift(o.mul(o.sel(ok,dx,0),round(fc*2^8)),19));
phi1=o.shift(o.mul(fixed95_horner(o,x,round(c1*2^24)),x),22);
res=o.sel(ok,wrap(o.sub(d1,phi1)),0);
tau=o.i24(o.shift(o.mul(res,round(-1e9/(2*pi*5*p.f0)*2^10)),25)); % Q9 ns
    function v=wrap(b)
        lim=round(pi*2^24);twice=round(2*pi*2^24);
        v=o.sel(o.ge(b,lim+1),o.sub(b,twice),o.sel(o.ge(-lim-1,b),o.add(b,twice),b));
    end
    function v=qin(xv)
        v=o.i24(o.shift(xv,-23));
    end
    function v=good(i,q)
        mag2=o.add(o.mul(i,i),o.mul(q,q));
        v=o.mul(o.ge(mag2,ceil(.02^2*2^46)),o.ge(floor(.85^2*2^46),mag2));
    end
    function v=angleQ(i,q,name)
        if o.graph()
            o.g.sub(name,@cordic_graph);o.g.link(name,i,q);v=name;
        else,v=fixed95_phase(o,i,q);end
    end
end
function cordic_graph(g)
g.input({'x','y'}); v=fixed95_phase(fixed95_math(g),'x','y');g.output({'angleQ24'},{v});
end
