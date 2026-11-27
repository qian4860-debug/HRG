function seeds=timing56_seed(speed)
% 单位 mrad/s。负、零、正三次运行分别使用不同的电压噪声和抖动流。
% 相同速率的 A/B 与各时序工况共用同一流，便于比较干预差值。
rates=[-.3,0,.3];
bank=[78071,1297371,1708713;91081,2099971,3108807;123091,3719991,4933011];
k=find(speed==rates,1);assert(~isempty(k),'速率不在冻结的测试网格。');
seeds=bank(k,:);
end
