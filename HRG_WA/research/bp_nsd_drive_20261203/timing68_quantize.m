function [u,s]=timing68_quantize(raw,s,p)
% 仅处理一帧的驱动窗，误差状态和双路伪随机序列位置在关断窗保持。输入、输出单位 V。
if isempty(s)
    s=struct('z1',[0 0],'z2',[0 0],'position',0,'frames',0,'clipped_samples',0, ...
        'peak_error_state_LSB',0,'carrier_sum_sq_V2',0,'sample_sum_sq_V2',0,'carrier_sum_V',zeros(2,2));
end
lsb=p.step;lo=p.low_code;hi=p.high_code;
if p.dither
    indices=mod(s.position+(0:size(raw,1)-1)'+p.offsets,numel(p.pattern))+1;
    d=.5*p.pattern(indices);s.position=mod(s.position+size(raw,1),numel(p.pattern));
else
    d=zeros(size(raw));
end
v=raw/lsb;
if p.shape
    % 误差定义为未加抖动的内部值减输出码，正反馈系数与这一符号约定成对使用。
    z1=s.z1;z2=s.z2;code=zeros(size(v));peak=s.peak_error_state_LSB;clips=0;a=p.coefficient;
    for ch=1:2
        h=z1(ch);g=z2(ch);
        for k=1:size(v,1)
            w=v(k,ch)+a*h-g;q=round(w+d(k,ch));
            if q<lo || q>hi,clips=clips+1;q=max(lo,min(hi,q));end
            code(k,ch)=q;g=h;h=w-q;peak=max(peak,abs(h));
        end
        z1(ch)=h;z2(ch)=g;
    end
    s.z1=z1;s.z2=z2;s.peak_error_state_LSB=peak;s.clipped_samples=s.clipped_samples+clips;
else
    code=round(v+d);s.clipped_samples=s.clipped_samples+nnz(code<lo | code>hi);
    code=min(hi,max(lo,code));
end
u=lsb*code;err=u-raw;projection=p.project*err;
% 记录双轴每帧的载波双边正交分量及物理拍总误差，避免把带内重分配解释为总噪声降低。
s.frames=s.frames+1;s.carrier_sum_sq_V2=s.carrier_sum_sq_V2+sum(projection.^2,'all');
s.sample_sum_sq_V2=s.sample_sum_sq_V2+sum(err.^2,'all');s.carrier_sum_V=s.carrier_sum_V+projection;
end
