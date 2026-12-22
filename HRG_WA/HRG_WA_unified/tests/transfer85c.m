function T=transfer85c(cache,qcache,dest)
% 在固定原标定下做迁移。编号1是默认硬件，2是更细量化，3是同种子六秒延长试验。
% 不按误差切换参数；原量化和细量化共用末秒，延长另列(1,6]和(5,6]。
f=jsondecode(fileread(fullfile(fileparts(mfilename('fullpath')),'fit85c.json')));
v=f(3);rows=struct([]);
for arm=1:3
    ids=[10 15 31 57 59 61 4 8 32];windows=[1 2];
    if arm==3,ids=[31 57 61];windows=[1 2;1 6;5 6];end
    for id=ids
        [p,seed]=case85c(id);w=p.omega*1e6;other=id+(w~=0)*(1+(id<41));
        q=0;Z=zeros(size(windows,1),2);
        for i=[id other]
            q=q+1;
            switch arm
                case 1,a=load(fullfile(cache,sprintf('m3_%02d.mat',i)));
                case 2,a=load(fullfile(qcache,sprintf('Q3_m3_%02d.mat',i)));
                case 3,a=load(fullfile(cache,'long',sprintf('m3_%02d.mat',i)));
            end
            assert(a.seed==seed && a.p.omega*1e6==w*(-1)^(q-1) && ~any(a.r.clips));
            r=a.r;angle=bias85b(r.az,r.s3,r.phi2,r.gain,v.coeff)*(1e6/v.gain);
            for j=1:size(windows,1)
                I=r.t>windows(j,1) & r.t<=windows(j,2);t=r.t(I);b=t-mean(t);
                assert(numel(t)==1700*diff(windows(j,:)));
                Z(j,q)=(b'*angle(I))/(b'*b);
            end
        end
        for j=1:size(windows,1)
            e=NaN;if w~=0,e=100*(diff(Z(j,:))/(-2*w)-1);end
            rec=struct('arm',arm,'id',id,'other',other,'speed',-w,'start_s',windows(j,1),...
                'end_s',windows(j,2),'even',mean(Z(j,:)),'scale_pct',e);
            if isempty(rows),rows=rec;else,rows(end+1)=rec;end %#ok<AGROW>
        end
    end
end
T=struct2table(rows);disp(T);
for id=[31 57 61]
    J=T.id==id & T.end_s==2 & T.arm~=2;
    assert(abs(diff(T.scale_pct(J)))<1e-6);
end
writetable(T,fullfile(dest,'transfer85c.csv'));
end
