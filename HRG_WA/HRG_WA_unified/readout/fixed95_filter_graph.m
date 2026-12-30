function fixed95_filter_graph(g,p,allpass)
% 选择标量一阶均衡或全通递推，乘加末端舍入到 Q22。
% Q22 signed samples. Q22 alpha/beta, Q23 repole and AP. One MAC rounding.
o=fixed95_math(g);
if allpass
    g.input({'cv','apCoeff'});u=q('cv',22); k=q('apCoeff',23);
    g.delay('Xz',p.Ts);g.wire(u,'Xz');g.delay('Yz',p.Ts);
    mac=o.add(o.mul('Xz',2^23),o.mul(k,o.sub(u,'Yz')));
    y=o.i24(o.shift(mac,23));g.wire(y,'Yz');
    g.output({'y'},{o.mul(y,2^-22)});
else
    g.input({'u','alpha','beta','repole'});
    u=q('u',22); a=q('alpha',22); b=q('beta',22); r=q('repole',23);
    g.delay('Last',p.Ts);g.wire(u,'Last');g.delay('Memory',p.Ts);
    mac=o.add(o.mul(2,o.add(o.mul(a,u),o.mul(b,'Last'))),o.mul(r,'Memory'));
    y=o.i24(o.shift(mac,23));g.wire(y,'Memory');
    g.output({'v'},{o.mul(y,2^-22)});
end
    function z=q(x,k)
        z=o.i24(o.shift(x,-k));
    end
end
