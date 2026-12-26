function args=profile92(nominal,loaded,slope,scenario)
% 选择独立检定工单。nominal 为被测件的已登记档位，不能按装载表反查。
% loaded 是写入控制器的标定值（mHz），slope 同一张表的热斜率（Hz/°C）。
% 试验用失效工单替换正常工单。缺失或不唯一时关闭资格。
if nargin<4,scenario="clean";end
args={nominal,loaded,slope,0,0,0,0,0,0,0};
if ~isscalar(nominal) || ~ismember(nominal,[50 100]),return;end
file=fullfile(fileparts(mfilename('fullpath')),'profile92_table.csv');
if ~isfile(file),return;end
T=readtable(file,'TextType','string');
q=T.nominal==nominal & T.seed==9200 & T.scenario==string(scenario);
if nnz(q)~=1,return;end
args={nominal,loaded,slope,T.forward(q),T.reverse(q),T.witness(q),...
    T.axisLeak(q),T.slopeCheck(q),T.hold_mHz(q),T.fresh(q)};
end
