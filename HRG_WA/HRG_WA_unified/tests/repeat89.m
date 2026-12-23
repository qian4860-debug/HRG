function T=repeat89(folder,dest)
% 不将不同求和次序的浮点末位漂移传播进量化反馈。冻结首轮标定文件用于复跑。
if nargin<2,dest=fileparts(mfilename('fullpath'));end
rows={};
for k={'cal89','probe89_fit','probe89_score','probe89_controls','probe89_spectrum'}
    file=[k{1} '.csv'];A=readtable(fullfile(dest,file));B=readtable(fullfile(folder,file));
    assert(isequal(size(A),size(B)) && isequal(A.Properties.VariableNames,B.Properties.VariableNames));
    for f=A.Properties.VariableNames
        a=A.(f{1});b=B.(f{1});err=0;tol=0;
        if isnumeric(a)
            assert(isequaln(a(~isfinite(a)),b(~isfinite(b))) && isequal(isfinite(a),isfinite(b)));
            q=abs(a-b);err=max([q(isfinite(q));0]);
            if ismember(f{1},{'fcA','fcB','fc'}),tol=1e-5;end % Hz
            if ismember(f{1},{'g','gA','gB','dA','dB','realH','imagH'}),tol=1e-10;end
            if endsWith(f{1},'_ppm') || ismember(f{1},{'condJ','phase_urad'}),tol=1e-4;end
            assert(err<=tol,'重复标定超限 %s %s',file,f{1});
        else
            assert(isequaln(a,b));
        end
        rows{end+1}=struct('tableName',string(k{1}),'column',string(f{1}),...
            'error',err,'tolerance',tol); %#ok<AGROW>
    end
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,'repeat89.csv'));
end
