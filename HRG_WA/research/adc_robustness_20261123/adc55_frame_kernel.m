function K=adc55_frame_kernel(c)
% 预计算线性机电状态在各时隙的映射。驱动窗仍逐拍生成和量化DAC；检测窗逐拍量化ADC。
% 限于第54号周期载波、固定门控、无起振种子的配置，ADC延迟须在下一驱动窗以前结束。
assert(c.periodicCarrier && ~c.continuous && c.driveEnd==c.n && c.validEnd-c.validStart==c.n);
assert(c.validEnd+c.adcLatency<c.frame && c.p.dac_divisor==1 && ~c.p.seed_enabled && ~isfield(c,'dacShape'));
phase=0;if isfield(c,'carrierPhase_rad'),phase=c.carrierPhase_rad;end
angle=(0:c.n-1)'*c.Ts*c.w+phase;
K.drive=[cos(angle),sin(angle)]; v=mod(c.validStart+(0:c.n-1),c.n)+1;
K.sense=K.drive(v,:); n=c.stateCount;
% 换接到检测前的状态 x0 = K.base*x + K.input*u，u 为两路实际DAC电压的交错采样。
impulse=zeros(n,2*c.n); B=c.Bd;
for j=c.n:-1:1
    impulse(:,2*j-1:2*j)=B; B=c.Ad*B;
end
pre=c.Af^(c.senseStart-c.driveEnd);
K.base=pre*(c.Ad^c.driveEnd); K.input=pre*impulse;
count=c.validEnd-c.senseStart; K.cv=zeros(2*count,n); P=eye(n);
K.motion=zeros(4,n);
for j=1:count
    K.cv(2*j-1:2*j,:)=c.pickoff*P;
    q=j-(c.validStart-c.senseStart);
    if q>0
        K.motion=K.motion+[K.sense(q,1)*eye(2);K.sense(q,2)*eye(2)]*c.motion*P;
    end
    P=c.As*P;
end
K.motion=(2/c.n)*K.motion; K.advance=c.Af^(c.frame-c.validEnd)*P;
end
