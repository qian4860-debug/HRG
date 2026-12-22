function report=check85c_nav(cache,project,dest,modes,ids,navCache)
% 对原生整机每条载波输出及发布口逐帧核对。中间文件只作比较，不参与整机仿真。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<6,navCache=cache;end
if nargin<4,modes=1:3;end
if nargin<5,ids=[4 8 10 12 18 19 31 33 57 58 63:68];end
fit=jsondecode(fileread(fullfile(root,'tests','fit85c.json')));
keys=strsplit('held ready corrAng rate80 rate480 refUse angleValid dirValid epoch anglePublished directionPublished accepted code angleBound blank cmHealthy cmReason bias probeCode cmValid common domain temp86 q86 common86 thermalOK ap86 uE86 phase86 U86 boundOK residual86 reason86 witness86');
numeric={'held','corrAng','rate80','rate480','anglePublished','angleBound','bias','common','temp86','q86','common86','ap86','uE86','phase86','U86','residual86','witness86'};
disc=~ismember(keys,numeric);
rows=struct([]);peak=zeros(size(keys));changes=peak;
for m=modes
    for i=ids
        v=load(fullfile(navCache,sprintf('NavC_m%d_%02d.mat',m,i)));r=v.r;
        ref=i;if i==18 || i==19,ref=4;end
        a=load(fullfile(cache,sprintf('m%d_%02d.mat',m,ref)));err=0;
        for name=fieldnames(a.r)'
            field=name{1};err=max(err,max(abs(r.(field)-a.r.(field))));
        end
        o=replay85c(a.r,project,m,fit,v.freeze);e=zeros(size(keys));neq=e;
        for j=1:numel(keys)
            z=abs(double(o.(keys{j}))-r.(keys{j}));e(j)=max(z);neq(j)=nnz(z);
        end
        peak=max(peak,e);changes=changes+neq;
        k=find(r.accepted);hold=k(r.t(k)>=.8 & r.t(k)<1.6);
        row=struct('mode',m,'id',i,'frames',v.p.frames,'carrierError',err,'navError',max(e),...
            'mismatches',sum(neq(disc)),'fault',v.freeze,'badDuring',nnz(r.probeCode(hold)),...
            'usable',nnz(r.boundOK),'duringFaultUsable',nnz(r.boundOK(hold)),...
            'eligible',nnz(r.thermalOK(r.t>1)),'occupancy',numel(hold),'firstCode',r.probeCode(hold(1)),'recovery',nnz(r.probeCode==3),...
            'activity',nnz(r.cmReason==6),'thermAlarms',nnz(r.probeCode==2),...
            'stillBad',nnz(r.directionPublished(r.t>1))*(v.p.omega==0),'lastValid',nnz(r.angleValid(r.t>1)));
        if isempty(rows),rows=row;else,rows(end+1)=row;end %#ok<AGROW>
        if row.mismatches || row.navError>1e-7 || err>1e-8
            disp(row);disp(table(keys',e',neq','VariableNames',{'name','maxAbs','diff'}));
        end
    end
end
T=struct2table(rows);
report=struct('release',version('-release'),'modes',modes,'ids',ids,'count',height(T),'frames',sum(T.frames),...
    'carrierMax',max(T.carrierError),'navMax',max(peak),'discreteDifferences',sum(changes(disc)),...
    'discrete',{keys(disc)},'keys',{keys},'peak',peak);
disp(report)
assert(report.carrierMax<1e-8 && report.navMax<1e-7 && report.discreteDifferences==0);
if ~isempty(dest)
    writetable(T,fullfile(dest,'linked85c.csv'));
    f=fopen(fullfile(dest,'linked85c.json'),'w','n','UTF-8');assert(f>=0);fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
end
end
