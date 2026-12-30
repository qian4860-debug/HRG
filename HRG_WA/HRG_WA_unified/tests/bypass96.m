function T=bypass96(cache,dest)
% 关闭新功能，对原整机首秒 76 口可复取的 48 个输出逐个核对。
m='WA96_Nav_N200';load_system(m);cl=onCleanup(@()close_system(m,0));rows={};
for Q=[30000 24000]
    base=load(fullfile(cache,sprintf('old_%d.mat',Q)));
    p=base.p;p.frames=1700;b=base.b;in=input96(m,p,b);a=coeff96(0,0);
    for k=fieldnames(a)',in=in.setVariable(k{1},a.(k{1}),'Workspace',m);end
    x=capture96(sim(in),p,b);I=1:p.frames+1;
    for key={'r','mp','nav'}
        switch key{1}
            case 'nav'
                n={'ready','angle_corr','rate80','rate480','angleValid','epoch','blank','domain','motion','motionValid'};
                A=x;B=base;
            otherwise
                A=x.(key{1});B=base.(key{1});n=fieldnames(A)';
        end
        for id=n
            if strcmp(id{1},'t'),continue,end
            d=A.(id{1})-B.(id{1})(I);
            rows{end+1}=struct('Q',Q,'field',string(id{1}),'samples',numel(d),'mismatch',nnz(d),'maxAbs',max(abs(d)));
        end
    end
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,'bypass96.csv'));
assert(height(T)==96 && ~any(T.mismatch));
end
