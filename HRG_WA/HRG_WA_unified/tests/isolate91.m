function T=isolate91(cache,n,project,dest)
% 事后机理诊断。以下变体不纳入预注册通过率，不能据此改变发布门。
if nargin<3,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<4,dest=fileparts(mfilename('fullpath'));end
F=jsondecode(fileread(fullfile(project,'HRG_WA_unified','tests','fit90.json')));
F=apply91(F,n);[~,m]=case91(n,2,0);assert(~bdIsLoaded(m));load_system(m);
done=onCleanup(@()close_system(m,0));rows={};
for horizon=[170 164]
    ids=[19 23];if horizon==170,ids=[2 19 23];end
    for id=ids
        variants="otherAngle";
        if id==2,variants=["noRC","nominal"];
        elseif horizon==164,variants=["short","otherAngle"];end
        for variant=variants
            js=0;if variant=="short",js=-1:1;end
            for j=js
                p=case91(n,id,j);
                if variant=="otherAngle",p.betaDeg=45;p.seedOffset=26000+id;end
                if variant=="noRC"
                    base=case91(n,1,j);p.decay=0;p.area=0;p.tau91=0;
                    p.phiTrim=base.phiTrim+.5*(2*pi/n-2*pi/800);
                end
                in=input91(m,p,2);
                if horizon~=170
                    in=in.setBlockParameter([m '/Thermal/Trend/Past'],'DelayLength',num2str(horizon));
                end
                r=capture91(sim(in),p.frames);I=r.t>1.2 & r.t<=2.2;
                active=find(r.active>.5);
                if ~isempty(active)
                    assert(max(abs(r.predC(active)-2*r.temp86(active)+r.temp86(active-horizon)))<1e-7);
                end
                save(fullfile(cache,sprintf('isolate%d_%d_%s_%d_%d.mat',n,horizon,variant,id,j)),'p','r');
                o=replay91(r,project,F,p,1);y=r.t(I)-mean(r.t(I));
                d=o.direction(I);
                rows{end+1}=struct('n',n,'id',id,'variant',variant,'beta',p.betaDeg,'seed',p.seedOffset,...
                    'omega',10*j,'lagFrames',horizon,'ramp',p.tempRate,'meanTempErr',mean(r.predC(I)-r.temp(I)),...
                    'rate',1e6*(y'*o.angle_corr(I))/(y'*y),'good',nnz(d==j & j~=0),...
                    'reverse',nnz(d*j<0),'fls',nnz(d~=0 & j==0),'valid',nnz(o.angleValid(I)),...
                    'clips',sum(r.clips)); %#ok<AGROW>
                fprintf('%d %s %d beta %g %d: %.6f\n',n,variant,horizon,p.betaDeg,j,rows{end}.rate);
            end
        end
    end
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,sprintf('isolate91_%d.csv',n)));
end
