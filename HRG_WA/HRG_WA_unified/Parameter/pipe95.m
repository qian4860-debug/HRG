function [a,k]=pipe95(chip)
% 根据芯片选择噪声、残余失真、抽取相位及唤醒丢样权重。
% #95-B aggregate converter envelope. No per-code silicon fits are available.
assert(ismember(chip,[2217 2255]));
if chip==2217
    R=77;bits=16;inl=.85;sfdr=88.03;snr=83.67;eff=20;
else
    R=92;bits=14;inl=.47;sfdr=80.46;snr=74.04;eff=18;
end
% 5 normalized boxes, phase R-3, input held R times. 2-sample linear phase.
h=1;for n=1:5,h=conv(h,ones(1,R)/R);end
allTaps=conv(h,ones(1,R));k=allTaps(R-2:R:end);
% Drop the first two fast conversions and the next seven refill samples.
lost=conv(h,ones(1,9));w=lost(R-2:R:end);w(end+1:5)=0;
assert(numel(k)==5 && abs(sum(k)-1)<1e-12 && max(abs(k-fliplr(k)))<1e-12);
for n=1:5
    a.(sprintf('p95_k%d',n))=k(n);
    a.(sprintf('p95_w%d',n))=w(n);
end
a.p95_c=sum(k.*(-2:2).^2)/2;
a.p95_inl=2*inl/2^bits;
a.p95_spur=10^(-sfdr/20);
a.p95_dac=.5*10^(-87.5/20);
a.p95_glitch=.025/2^14;
a.p95_noise=10^(-snr/20)/sqrt(2*R);
a.p95_eff=eff;
end
