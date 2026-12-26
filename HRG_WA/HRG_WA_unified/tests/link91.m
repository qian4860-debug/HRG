function D=link91(cache,n,project,dest,trimmed)
% 对读独立载波模型的 30 口与 MATLAB 桥接、导航的 30 口。含上电第零帧。
if nargin<3,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<4,dest=fileparts(mfilename('fullpath'));end
if nargin<5,trimmed=false;end
fit=jsondecode(fileread(fullfile(project,'HRG_WA_unified','tests','fit90.json')));
m=sprintf('WA91_Nav_N%d',n);fn='linked91_%d.csv';
if trimmed,fit=apply91(fit,n);m=sprintf('WA91_Trim_N%d',n);fn='retuned91_%d.csv';end
assert(~bdIsLoaded(m));load_system(m);
done=onCleanup(@()close_system(m,0));
keys=strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold bias probeCode cmValid common domain witnessCV witnessW3');
cont=strsplit('df angle_corr rate80 rate480 angle_rad bound_rad U86 residual86 bias common witnessCV witnessW3');
disc=strsplit('clips cvValid thermalOK active');
rows={};
for id=[2 4 19 28]
    js=0;if id==2,js=-1:1;end
    for j=js
        x=trace91(cache,n,id,j);p=x.p;r=x.r;
        in=input91(m,p,2,id);
        v=sim(in);y=v.yout;assert(y.numElements==60);
        o=replay91(r,project,fit,p,support91(id));
        names=fieldnames(r);names=names(2:end);assert(numel(names)==30);
        for k=1:60
            if k<=30,key=names{k};a=r.(key);di=ismember(key,disc);
            else,key=keys{k-30};a=o.(key);di=~ismember(key,cont);end
            b=double(y.getElement(k).Values.Data(:));a=double(a(:));
            assert(numel(b)==3741 && numel(a)==3741 && all(isfinite(a+b)),key);
            e=max(abs(a-b));neq=nnz(a~=b);
            rows{end+1}=struct('n',n,'id',id,'omega',10*j,'port',k,'key',string(key),'frames',numel(a),...
                'discrete',double(di),'maxAbs',e,'diff',neq,'pass',double((di && neq==0) || (~di && e<1e-7))); %#ok<AGROW>
            if ~rows{end}.pass,fprintf('Mismatch id%d %d %s %.6g %d\n',id,j,key,e,neq);end
        end
        fprintf('%s id%d sign%d\n',m,id,j);
    end
end
D=struct2table([rows{:}]);writetable(D,fullfile(dest,sprintf(fn,n)));
assert(all(D.pass==1));
end
