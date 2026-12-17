function v=perturb84b(s,kind)
% 压测时只改变辅助共模通道。freeze 与 dither 保留新鲜时标，失锁和过期独立注入。
v=add84_common(s,struct('sigma_rad',11e-6+(.5e-3-11e-6)*strcmp(kind,'noise')));
switch kind
    case {'normal','noise'}
    case {'freeze','dither'}
        k=find(v.commonValid,1);v.common_mHz(k:end)=v.common_mHz(k);
        if strcmp(kind,'dither')
            bit=mod(cumsum(v.refStrobe),2);
            v.common_mHz(k:end)=v.common_mHz(k:end)+bit(k:end)*2e-6*1700e3/(2*pi*425);
        end
    case 'unlock',v.commonValid(:)=0;
    case 'stale',v.commonT1=v.commonT1-425;
    otherwise,error('未知测试模式');
end
end
