function T=phase91_audit92(cache91,dest)
% 原始轨迹不入库。可对 run91 的外部缓存复核历史热相位折叠。
if nargin<2,dest=fileparts(mfilename('fullpath'));end
rows={};
for n=[200 256]
    for id=[2 14 15 19 23 27 29 31]
        for j=-1:1
            x=trace91(cache91,n,id,j);a=alias92(x.r.phi2,n,50+50*(id>27),id);a.omega=j*10;
            rows{end+1}=a; %#ok<AGROW>
        end
    end
end
T=struct2table([rows{:}]);writetable(T,fullfile(dest,'fold91_audit92.csv'));
end
