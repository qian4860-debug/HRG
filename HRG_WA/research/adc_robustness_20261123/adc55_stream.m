function stream=adc55_stream(c)
% 生成人工电压噪声/抖动的单位 RMS 序列。逐拍先用旧状态再更新，与 h68_reference 一致。
N=round(c.duration/c.Ts)+1; stream=zeros(N,4);
s=[c.p.noise_seed,c.p.noise_seed+1,c.p.adc_dither_seeds(:)'];
a=[1664525 1664525 69069 69069];b=[1013904223 1013904223 1 1];
for j=1:N
    stream(j,:)=sqrt(12)*(s/2^32-.5);
    s=mod(a.*s+b,2^32);
end
end
