function A=develop92_direction(cache91,project,dest)
% 仅重放第91号开发集，未纳入第92号盲测数字。可用 sweep91 生成 cache91。
if nargin<2,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
if nargin<3,dest=fileparts(mfilename('fullpath'));end
R=jsondecode(fileread(fullfile(project,'HRG_WA_unified','tests','fit90.json')));
rows={};
for n=[200 256]
    F=apply91(R,n);
    for id=[2:11 34 35]
        for j=-1:1
            x=trace91(cache91,n,id,j);o=replay91(x.r,project,F,x.p,support91(id));
            [q,v,sl]=direction92(o.rate80,o.rate480,o.ready,o.angleValid,o.blank);
            assert(all(v==(q~=0)) && ~any(q(~o.ready | ~o.angleValid | o.blank)));
            I=x.r.t>1.2 & x.r.t<=2.2;E=x.r.t>1 & x.r.t<=2;assert(nnz(I)==1700 && nnz(E)==1700);
            z=o.direction(I);s=q(I);w=q(E);a=abs(sl(I))*1000;
            rows{end+1}=struct('n',n,'id',id,'omega',10*j,'oldGood',nnz(z==j & j~=0),...
                'oldReverse',nnz(z*j<0),'oldFalse',nnz(z~=0 & j==0),'good',nnz(s==j & j~=0),...
                'reverse',nnz(s*j<0),'falseStatic',nnz(s~=0 & j==0),'earlyGood',nnz(w==j & j~=0),...
                'earlyReverse',nnz(w*j<0),'earlyFalse',nnz(w~=0 & j==0),'minSlowUrads',min(a),...
                'maxSlowUrads',max(a)); %#ok<AGROW>
        end
    end
end
A=struct2table([rows{:}]);writetable(A,fullfile(dest,'direction92_development.csv'));
end
