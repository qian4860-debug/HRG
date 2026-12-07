function [u,s]=dac72_memory(raw,s,p,taps)
% 在第71号原有数字调制器前补偿跨窗残留。仅用上一个有效窗的末码，不读取模拟端末电压。
% Q24伏特与Q12码值对齐。负数也按加半后向下取整，便于RTL用算术右移实现。
if isempty(s),prev=[0 0];else,prev=s.prev_code;end
corr=floor((taps.*prev+2048)/4096);
cmd=(round(raw*2^24)-corr)/2^24;
[u,s,tr]=dac71_def12_q12(cmd,s,p,true);
s.prev_code=tr.code(end,:);
% 撤销子模块以预补偿命令为参考的统计，统一与原始指令比较，避免把补偿本身漏记。
old=u-cmd;actual=u-raw;
s.carrier_sum_sq_V2=s.carrier_sum_sq_V2+sum((p.project*actual).^2-(p.project*old).^2,'all');
s.sample_sum_sq_V2=s.sample_sum_sq_V2+sum(actual.^2-old.^2,'all');
s.carrier_sum_V=s.carrier_sum_V+p.project*(actual-old);
end
