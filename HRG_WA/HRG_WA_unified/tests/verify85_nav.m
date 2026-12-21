function report=verify85_nav(project,cache,dest,modes,reuse)
% 直接运行包含载波、量测桥、84C 全图的原生模型。离线MATLAB从同帧可测量重算，不经事件标签。
% 同时与独立的 parsim 载波回放逐帧核对，方向/历元与斜率均按实际有效输出打分。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<3,dest=fullfile(root,'tests');end
if nargin<4,modes=1:3;end
if nargin<5,reuse=false;end
fits=jsondecode(fileread(fullfile(root,'tests','fit85.json')));
keys=strsplit('held ready corrAng rate80 rate480 refUse angleValid dirValid epoch anglePublished directionPublished accepted code angleBound blank cmHealthy cmReason');
obs=strsplit('E s3 az phi2 lead clips temp');exact=[2 6 7 8 9 11 12 13 15 16 17];
names={'WA85_Nav_Continuous','WA85_Nav_TDM_NonMux','WA85_Nav_TDM_Mux'};
report=struct('release',version('-release'),'runs',0,'frames',0,'metricsFrom_s',1,'keys',{keys},...
    'exact',{keys(exact)},'maxAbs',0,'carrierMaxAbs',0,'different',0);
rows=struct([]);
for m=modes
    model=names{m};assert(~bdIsLoaded(model));load_system(fullfile(root,'final',[model '.slx']));
    done=onCleanup(@()close_system(model,0));
    for j=10:12
        d=load(fullfile(cache,sprintf('m%d_case%02d.mat',m,j)));p=d.p;
        file=fullfile(cache,sprintf('linked85_%d_%d.mat',m,j));
        if ~reuse
            in=input85(model,p,m);in=in.setModelParameter('SimulationMode','accelerator');
            result=sim(in);y=result.yout;assert(y.numElements==numel(obs)+numel(keys));
            for k=1:y.numElements
                trace=y.getElement(k).Values;values=double(trace.Data(:));
                assert(numel(values)==p.frames+1 && all(isfinite(values)) && max(abs(trace.Time(:)-(0:p.frames)'/1700))<1e-12);
                if k<=numel(obs),r.(obs{k})=values(2:end);else,nav.(keys{k-numel(obs)})=values;end
            end
            save(file,'r','nav','p');
        else
            q=load(file);assert(isequal(q.p,p));r=q.r;nav=q.nav;
        end
        carrierDiff=0;
        for k=1:numel(obs),key=obs{k};carrierDiff=max(carrierDiff,max(abs(r.(key)-d.r.(key))));end
        s=nav85_inputs(r,project,fits(m).fit);o=run84c_case(s);
        err=zeros(size(keys));neq=0;
        for k=1:numel(keys)
            x=double(o.(keys{k}));z=nav.(keys{k});err(k)=max(abs(z-x));
            if ismember(k,exact),neq=neq+nnz(x~=z);end
        end
        fprintf('Linked %d/%d: numerical %.4g, carrier %.4g, mismatches %d\n',m,j,max(err),carrierDiff,neq);
        report.runs=report.runs+1;report.frames=report.frames+p.frames;
        report.maxAbs=max([report.maxAbs err]);report.different=report.different+neq;
        report.carrierMaxAbs=max(report.carrierMaxAbs,carrierDiff);
        for arm=0:1
            if arm==0
                a=run84c_case(nav85_inputs(r,project));
            else
                a=nav;
            end
            t=(0:p.frames)'/1700;idx=t>1;ok=logical(a.angleValid);
            starts=find(ok & ~[false;ok(1:end-1)]);
            angErr=a.anglePublished(ok)-p.omega*(t(ok)-t(starts(a.epoch(ok))));
            u=a.directionPublished(idx);v=sign(p.omega);
            fit=polyfit(t(idx),a.corrAng(idx),1);
            row=struct('mode',m,'test',j,'localFit',arm,'omega_urad_s',1e6*p.omega,...
                'slope_urad_s',fit(1)*1e6,'angleFrames',nnz(ok(2:end)),'angleLastSec',nnz(idx&ok),...
                'peakAngleError_urad',1e6*max([0;abs(angErr)]),'epochCount',numel(starts),...
                'same',nnz(v~=0 & u==v),'reverse',nnz(u*v<0),'staticBad',nnz(v==0 & u~=0),...
                'opportunities',numel(u),'packets',nnz(a.accepted),'cmHealthy',nnz(a.cmHealthy),...
                'cmActivityTrips',nnz(a.cmReason==6),'refUsed',nnz(a.refUse),'finalDf_mHz',a.held(end));
            if isempty(rows),rows=row;else,rows(end+1)=row;end %#ok<AGROW>
        end
    end
    clear done
end
T=struct2table(rows);disp(T(:,[1:5 10:12 14:17]));
for m=modes
    f=T(T.localFit==1 & T.mode==m,:);slope=f.slope_urad_s;
    report.modes(m)=struct('mode',m,'rates',slope','zero_urad_s',slope(2),...
        'differentialError_pct',100*abs((slope(3)-slope(1))/20-1),...
        'same',sum(f.same),'moving',3400,'reverse',sum(f.reverse),'staticBad',sum(f.staticBad));
end
if numel(modes)==3
    writetable(T,fullfile(dest,'navigation85.csv'));report.rawToCalibrated=rows;
    fid=fopen(fullfile(dest,'navigation85.json'),'w','n','UTF-8');assert(fid>=0);
    fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(fid);
end
assert(report.different==0 && report.maxAbs<1e-7 && report.carrierMaxAbs<1e-7);
end
