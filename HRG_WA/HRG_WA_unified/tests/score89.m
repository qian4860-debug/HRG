function [N,P]=score89(cache,project,dest,ids)
if nargin<2,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<3,dest=fileparts(mfilename('fullpath'));end
if nargin<4,ids=1:46;end
fit=jsondecode(fileread(fullfile(project,'HRG_WA_unified','tests','fit85d.json')));
nav={};pairs={};L=readtable(fullfile(dest,'probe89_spectrum.csv'),'TextType','string');
L=sortrows(L(L.key=="elec" & L.temp==25 & L.Hz==6800,:),'channel');
H=complex(L.realH,L.imagH);
for id=ids
    for j=-1:1
        x=trace89(cache,id,j);r=x.r;p=x.p;
        truth=atan2(2*(r.x.*r.y+r.vx.*r.vy),r.x.^2+r.vx.^2-r.y.^2-r.vy.^2);
        I=r.t>1;t=r.t(I);t=t-mean(t);slope=@(a)1e6*(t'*a(I))/(t'*t);
        o=replay85d(r,project,2,fit);d=o.direction(I);show=NaN;
        % 仅角显示校正的阴性对照。TX已补，控制仍用原I/Q，不能改变机械斜率。
        if id==11
            xx=complex(r.ix,r.qx)/H(1);yy=complex(r.iy,r.qy)/H(2);
            displayAngle=atan2(2*real(xx.*conj(yy)),abs(xx).^2-abs(yy).^2);
            show=slope(-unwrap(displayAngle)/(4*p.B));
        end
        err=angle(exp(1i*(r.az-truth)))*2.5e5;
        nav{end+1}=struct('id',id,'arm',string(x.name),'omega',j*10,...
            'raw',slope(-unwrap(r.az)/(4*p.B)),'mechanical',slope(-unwrap(truth)/(4*p.B)),...
            'corrected',slope(o.angle_corr),'displayOnlyRaw',show,'readBias',mean(err(I)),...
            'readStd',std(err(I),1),'meanS3',mean(r.s3(I)),'meanE',mean(r.E(I)),...
            'detune',slope(unwrap(r.phi2))*1e-6/(4*pi),'valid',nnz(o.angleValid(I)),...
            'good',nnz(d==j & j~=0),'reverse',nnz(d*j<0),'falseStatic',nnz(d~=0 & j==0),...
            'domain',nnz(o.domain(I)),'thermalOK',nnz(r.thermalOK(I)),'clips',sum(r.clips)); %#ok<AGROW>
    end
    z=struct2table([nav{end-2:end}]);sc=@(v)(v(3)-v(1))/20;
    gate=abs(sc(z.corrected)-1)<=.02 && abs(z.corrected(2))<=2 && ...
       sum(z.falseStatic)==0 && sum(z.good)==3400 && sum(z.valid)==5100 && sum(z.clips)==0;
    pairs{end+1}=struct('id',id,'arm',string(x.name),'zero',z.corrected(2),...
        'scale',sc(z.corrected),'rawZero',z.raw(2),'mechZero',z.mechanical(2),...
        'mechScale',sc(z.mechanical),'readBias',z.readBias(2),'falseStatic',sum(z.falseStatic),...
        'good',sum(z.good),'reverse',sum(z.reverse),'valid',sum(z.valid),'domain',sum(z.domain),...
        'clips',sum(z.clips),'pass',double(gate)); %#ok<AGROW>
end
N=struct2table([nav{:}]);P=struct2table([pairs{:}]);
writetable(N,fullfile(dest,'nav89.csv'));writetable(P,fullfile(dest,'pairs89.csv'));
end
