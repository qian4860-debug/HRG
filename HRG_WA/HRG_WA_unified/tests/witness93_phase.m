function [iA,qA,iB,qB] = witness93_phase(p,dA,dB,seed,extra)
% 两条独立、同步、连续正弦校准链，前向试验激励。估计器只接收已量化的 I/Q。
% dA、dB 是相对 p.pa、p.pb 的附加极点漂移。extra 用于见证链自身失效。
% 每帧第 2、3 周期参与相关，下一帧开始时给出结果，首拍不可用。
if nargin<5,extra=struct;end
if ~isfield(extra,'lagA'),extra.lagA=0;end % rad，余量时延对应负相位
if ~isfield(extra,'lagB'),extra.lagB=0;end
if ~isfield(extra,'noise'),extra.noise=p.adcRms;end
if ~isfield(extra,'level'),extra.level=.64;end
n=p.n91;F=p.frames;assert(p.frame==4*n && p.fs==n*p.f0);
stream=RandStream('mt19937ar','Seed',seed);
k=(0:F)'*p.frame/p.fs;T=p.tempC+p.tempRate*k;
w=2*pi/n;ref=exp(1i*w*(n:3*n-1));prev=exp(-1i*w);
[iA,qA]=probe(p.pa,dA,p.gA,.002+p.tc,extra.lagA);
[iB,qB]=probe(p.pb,dB,p.gB,.002-p.tc,extra.lagB);
    function [i,q]=probe(f0,d,g,tc,lag)
        r=1+tc*(T-25);
        z=exp(-2*pi*f0*(1+d(:))./(p.fs*r));
        h=(extra.level*g*r).*(1-z)./(1-z*prev).*exp(1i*lag(:));
        % 精确一阶递推的正弦特解与自然响应，参数每帧更新，跨帧保持电容状态。
        initial=real(h*prev);delta=zeros(F,1);tail=0;
        for j=1:F
            delta(j)=tail-initial(j);
            tail=initial(j)+delta(j)*z(j)^(4*n);
        end
        i=zeros(F+1,1);q=i;
        for j=1:256:F
            idx=j:min(F,j+255);
            v=real(h(idx)*ref)+delta(idx).*z(idx).^(n+1:3*n);
            v=v+extra.noise*randn(stream,numel(idx),2*n);
            adc=max(-32768,min(32767,round(v*32768)))/32768;
            iq=(adc*ref')/n;
            iq(any(abs(adc)>=32767/32768,2))=0;
            i(idx+1)=real(iq);q(idx+1)=imag(iq);
        end
    end
end
