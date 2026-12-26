function [diff_mrad,nsA,nsB,single,valid,alarm,detA,detB]=track93_phasepair(p,IA,QA,IA3,QA3,IB,QB,IB3,QB3,T_hat)
% 仅供校准试验。所需独立条件是已知模拟极点阶数、无未知色散、两频共享时延。
dT=T_hat-25;ok=abs(dT)<=70;dT(~ok)=0;
[ra,ta,sa,da,va]=one('A',IA,QA,IA3,QA3);
[rb,tb,sb,db,vb]=one('B',IB,QB,IB3,QB3);
valid=double(ok & va & vb);
diff_mrad=smooth(ra-rb);nsA=smooth(ta);nsB=smooth(tb);
single=smooth(sa-sb);detA=smooth(da);detB=smooth(db);
alarm=double(abs(nsA)>2 | abs(nsB)>2);
    function [corrected,tau,raw,det,en]=one(id,i,q,i3,q3)
        a=(2*pi*p.(['fc' id '0'])/p.fs)./(1+dT*p.(['tc' id]));
        z=exp(-a);
        [e1,k1]=tone(1,i,q,a,z);[e3,k3]=tone(3,i3,q3,a,z);
        det=k3-3*k1;
        fraction=(e3-3*e1)./det;
        corrected=1e3*(fraction.*k1);
        tau=(-1e9/(2*pi*p.f0))*(e1-fraction.*k1);
        raw=1e3*e1;
        en=i>.08 & i3>.08;
    end
    function [e,k]=tone(h,i,q,a,z)
        w=2*pi*h*p.f0/p.fs;r=1-z*cos(w);s=z*sin(w);
        i(i<=.08)=1;e=atan2(q,i)-atan2(-s,r);
        k=(a.*s)./(r.*r+s.*s);
    end
    function y=smooth(x)
        y=zeros(size(x));s=0;
        for j=1:numel(x)
            if valid(j),s=s+(x(j)-s)/32;end
            y(j)=s;
        end
    end
end
