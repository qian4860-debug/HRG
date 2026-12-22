function R=compare8788(cache,dest)
% 原生双链直通与85D回归。含路由、状态保留、失配与驱检切换的28端口逐帧核对。
if nargin<2,dest=fileparts(mfilename('fullpath'));end
old={'WA85D_Continuous','WA85D_TDM_NonMux','WA85D_TDM_Mux'};
rows={};R=struct();R.frames=0;R.discrete=0;R.max=0;R.mirror=0;
for j=1:8
    for id=[-1 -2 -3 9]
        x=trace8788(cache,j,id);
        if id==9
            a=trace8788(cache,j,1);z=a.r;
        else
            z=carrier8788_matlab(x.p,x.mode,x.shared);
            R.frames=R.frames+x.p.frames;
        end
        mirror=j<=3 && id==-1;
        if mirror
            m=old{j};assert(~bdIsLoaded(m));load_system(m);clean=onCleanup(@()close_system(m,0));
            in=input85(m,x.p,x.mode);in=in.setModelParameter('SimulationMode','accelerator');
            q=sim(in);v=q.yout;clear clean
        end
        names=fieldnames(x.r);
        for k=1:28
            key=names{k};w=x.r.(key);e=abs(w-z.(key));baseDelta=NaN;
            if mirror
                baseDelta=max(abs(w-double(v.getElement(k).Values.Data(:))));
                R.mirror=max(R.mirror,baseDelta);
            end
            discrete=ismember(key,{'cvValid','thermalOK','clips'});
            rows{end+1}=struct('arch',j,'id',id,'port',string(key),'n',numel(w),...
                'discrete',discrete,'neq',nnz(e),'maximum',max(e),'oldSLX',baseDelta); %#ok<AGROW>
            if discrete,R.discrete=R.discrete+nnz(e);else,R.max=max(R.max,max(e));end
        end
        fprintf('j%d id%d max=%g discrete=%d legacy=%g\n',j,id,R.max,R.discrete,R.mirror);
    end
end
T=struct2table([rows{:}]);R.negative=max(T.maximum(T.id==9));
writetable(T,fullfile(dest,'compare8788.csv'));
R.pass=R.discrete==0 && R.max<1e-10 && R.mirror<1e-12 && R.negative==0;
f=fopen(fullfile(dest,'compare8788.json'),'w');fprintf(f,'%s\n',jsonencode(R,'PrettyPrint',true));fclose(f);
end
