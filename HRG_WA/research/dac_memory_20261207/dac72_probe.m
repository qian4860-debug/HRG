function bench=dac72_probe(pm,Ts,n,seed)
% 双极性独立开环探针。输入为模拟夹具配置，输出仅含电压观测、拟合量及保存到数字核的Q24系数。
% 两个前帧终值分别为±100 mV。每次在相同本帧激励下采样，差分消去静态基座。
t=(0:n-1)'*Ts;volts=.1;stream=RandStream('mt19937ar','Seed',seed);
dc=pm.dc_pedestal_offset_uV(:)'*1e-6;
response=exp(-t/10e-6)*pm.prev_frame_bleed_ratio(:)';
pos=dc+volts*response+mean(randn(stream,n,2,32),3)*.25e-6;
neg=dc-volts*response+mean(randn(stream,n,2,32),3)*.25e-6;
% 估计器只访问差分电压。前128拍做对数线性拟合，不按整机角度或速率挑选区间。
d=(pos-neg)/(2*volts);ix=1:128;
sg=sign(mean(d(ix,:),1));assert(all(d(ix,:).*sg>0,'all'));
co=[ones(128,1) t(ix)]\log(abs(d(ix,:)));
tau=-1./co(2,:);amp=sg.*exp(co(1,:));assert(all(tau>0));
bench=struct('pos_V',pos,'neg_V',neg,'amplitude',amp,'tau_s',tau, ...
    'tap_q24',round(2^24*(amp.*exp(-t./tau))),'Ts',Ts,'uses_gyro_truth',false);
end
