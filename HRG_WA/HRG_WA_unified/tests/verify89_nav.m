function T=verify89_nav(cache,project,dest)
% 58 路整机。载波逐口与分离图比较，导航逐口与 MATLAB 比较。
if nargin<3,dest=fileparts(mfilename('fullpath'));end
if nargin<2,project=fileparts(fileparts(dest));end
mode=2;root=fullfile(project,'HRG_WA_unified');fit=jsondecode(fileread(fullfile(root,'tests','fit85d.json')));
cKeys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');
nKeys=strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold bias probeCode cmValid common domain witnessCV witnessW3');
allKeys=[cKeys nKeys];
contN={'df','angle_corr','rate80','rate480','angle_rad','bound_rad','U86','residual86','bias','common','witnessCV','witnessW3'};
discMask=~ismember(nKeys,contN);


m='WA89_Nav_NonMux';load_system(fullfile(fileparts(dest),'final',[m '.slx']));
clean=onCleanup(@()close_system(m,0));rows={};
for id=[13 14 15 19 20 23 30]
    signs=0;if ismember(id,[13 20]),signs=-1:1;end
    for j=signs
        x=trace89(cache,id,j);p=x.p;in=input89(m,p,2);y=sim(in);v=y.yout;
        assert(v.numElements==58);
        [o,~]=replay85d(x.r,project,mode,fit,0);
        for k=1:58
            name=allKeys{k};
            if k<=28
                z=x.r.(name);disc=ismember(name,{'clips','cvValid','thermalOK'});
            else
                z=o.(name);disc=discMask(k-28);
            end
            e=abs(double(v.getElement(k).Values.Data(:))-double(z(:)));
            assert(numel(e)==3401 && all(isfinite(e)));
            rows{end+1}=struct('id',id,'signum',j,'port',string(name),'carrier',double(k<=28),...
                'discrete',double(disc),'neq',nnz(e),'maxAbs',max(e),'n',numel(e)); %#ok<AGROW>
        end
        fprintf('WA89_Nav_NonMux id%d sign%d complete\n',id,j);
    end
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,'linked89.csv'));
assert(~any(T.neq(T.discrete==1)) && max(T.maxAbs)<1e-7);
end
