function [c,nominalPickoff]=timing56_config(root,bits,beta,speed,offset_16,runSeeds,physicalSplitHz)
% 构建含物理采样偏移的五电极闭环。offset_16 为 X/Y 的十六分之一拍数，正值表示晚采。
% 在有效检测窗内提前采样仍落在同一连接时隙。提前组首个守护拍另按接通瞬间记余量。
arguments
    root (1,:) char
    bits (1,1) double {mustBeMember(bits,[12,16])}
    beta (1,1) double
    speed (1,1) double
    offset_16 (1,2) double {mustBeInteger}
    runSeeds (1,:) double {mustBeFinite,mustBeInteger,mustBeNonnegative}=[]
    physicalSplitHz (1,1) double {mustBeFinite}=.05
end
assert(all(abs(offset_16)<16),'偏移不得跨过一个完整采样周期。');
addpath(fullfile(root,'research','adc_robustness_20261123'),'-end');
c=adc55_config(bits,beta,speed,"both",1,root,.24,physicalSplitHz);
% 历史恒速试验使用冻结的三速率种子表。整轨动态试验显式传入自己的三个种子，物理速率可独立变化。
if isempty(runSeeds)
    seeds=timing56_seed(speed);
else
    assert(numel(runSeeds)==3 && all(runSeeds<2^32) && runSeeds(1)<2^32-1);seeds=runSeeds;
end
c.p.noise_seed=seeds(1);c.p.adc_dither_seeds=seeds(2:3)';
nominalPickoff=c.pickoff;
if ~any(offset_16),return;end
% 细步配置只取连续机电模型的感测矩阵，其数值积分时基不受板卡采样频率限制。
% 完整闭环继续使用上方 c 的 5.44 MS/s ADC，独立核验须能合成一个原感测拍。
extra=struct('Cs',720e-12,'bleed_R',1/(720e-12/2e-6-1e-10),'dac_bits',14,...
    'adc_span',2,'fs',16/c.Ts,'allow_adc_underclock',true);
% 分数拍观测矩阵与主步长必须来自同一物理频差。
fine=three_mode_split_config('tdm_shared',speed/1000,physicalSplitHz,beta,c.duration,bits,extra);
assert(c.validStart>c.senseStart && norm(fine.As^16-c.As,'fro')<1e-12*norm(c.As,'fro'));
for axis=1:2
    offset=offset_16(axis);
    if offset>0
        c.pickoff(axis,:)=nominalPickoff(axis,:)*fine.As^offset;
    elseif offset<0
        % 使用右除求提前时刻的观测行，检验重新推进后恢复相同的名义观测。
        F=fine.As^(-offset);row=nominalPickoff(axis,:)/F;
        assert(norm(row*F-nominalPickoff(axis,:))<1e-12*max(1,norm(nominalPickoff(axis,:))));
        c.pickoff(axis,:)=row;
    end
end
end
