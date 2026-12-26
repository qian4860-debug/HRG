function A=audit93_phase(dest)
% 独立逐 ADC 拍的 C/V 递推，对照分段解析见证源。只测物理激励发生器。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
rows={};
for n=[200,256]
    p=case92(n,50,50);p.frames=48;p.tempC=-7;p.tempRate=20;
    d=.0006*sign(sin((0:p.frames)'*2*pi/9));
    [ia,qa,ib,qb]=witness93_phase(p,d,-d,9300,struct('noise',0));
    for id='AB'
        if id=='A'
            fc=p.pa;g=p.gA;tc=.002+p.tc;drift=d;fast=complex(ia,qa);
        else
            fc=p.pb;g=p.gB;tc=.002-p.tc;drift=-d;fast=complex(ib,qb);
        end
        iq=zeros(size(fast));v=0;
        for j=1:p.frames
            T=p.tempC+p.tempRate*((j-1)*p.frame/p.fs);
            R=1+tc*(T-25);z=exp(-2*pi*fc*(1+drift(j))/(p.fs*R));acc=0;
            for k=0:4*n-1
                w=2*pi*k/n;
                v=z*v+(1-z)*.64*g*R*cos(w);
                if k>=n && k<3*n
                    code=round(v*32768);
                    assert(abs(code)<32767);
                    acc=acc+(code/32768)*complex(cos(w),-sin(w));
                end
            end
            iq(j+1)=acc/n;
        end
        err=max(abs(iq-fast));assert(err<1e-12);
        rows{end+1}=struct('N',n,'channel',string(id),'frames',p.frames,...
            'conversions',p.frames*4*n,'maxComplexError',err); %#ok<AGROW>
    end
end
A=struct2table([rows{:}]);writetable(A,fullfile(dest,'phase93_direct.csv'));
end
