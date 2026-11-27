function cal=timing56_estimate(cap)
% 从独立参考的 ADC 原码估计两路相对数字载波的等效延迟，单位 s。
% 每块的已知参考相位相对其首拍定义。未知而稳定的源路径相位与采样延迟不可分辨。
% 冻结质量门：锁定、满量程、幅值、拟合残差、块间一致性、预期小延迟范围。
cal=struct('ok',false,'reason','invalid_metadata','delay_s',[NaN NaN],...
    'amplitude_min_V',[NaN NaN],'residual_max_V',[NaN NaN],'spread_s',[NaN NaN]);
fields={'codes','sample_rate_Hz','frequency_Hz','phase_rad','adc_bits','span_Vpp','reference_locked'};
if ~isscalar(cap) || ~isstruct(cap) || ~all(isfield(cap,fields)),return;end
if ~isequal(cap.reference_locked,true),cal.reason='reference_unlocked';return;end
if ~isequal(cap.sample_rate_Hz,5440000) || ~isequal(cap.frequency_Hz,6800) || ...
        ~ismemberScalar(cap.adc_bits,[12,16]) || ~isequal(cap.span_Vpp,2),return;end
codes=cap.codes; phase=cap.phase_rad;
if ~isnumeric(codes) || ~isreal(codes) || ~isequal(size(codes),[3200,2,8]) || ...
        ~isnumeric(phase) || ~isreal(phase) || ~isequal(size(phase),[8,2]) || ...
        any(~isfinite(phase),'all') || any(~isfinite(codes),'all') || any(codes~=round(codes),'all')
    cal.reason='invalid_capture';return
end
if any(codes<=-2^(cap.adc_bits-1) | codes>=2^(cap.adc_bits-1)-1,'all')
    cal.reason='reference_clipped';return
end
omega=2*pi*cap.frequency_Hz; phaseN=(0:size(codes,1)-1)'*(omega/cap.sample_rate_Hz);
lsb=cap.span_Vpp/2^cap.adc_bits; delays=zeros(8,2); amp=delays; residual=delays;
for b=1:size(codes,3)
    for axis=1:2
        angle=phaseN+phase(b,axis); design=[cos(angle),sin(angle),ones(size(angle))];
        samples=double(codes(:,axis,b))*lsb; coeff=design\samples;
        % cos(wt+d) 的正交系数为 -sin(d)。DC 独立拟合，避免直流项污染相位。
        delays(b,axis)=atan2(-coeff(2),coeff(1))/omega;
        amp(b,axis)=hypot(coeff(1),coeff(2));
        residual(b,axis)=sqrt(mean((samples-design*coeff).^2));
    end
end
cal.amplitude_min_V=min(amp,[],1); cal.residual_max_V=max(residual,[],1);
cal.spread_s=max(delays,[],1)-min(delays,[],1);
estimate=mean(delays,1);
if any(cal.amplitude_min_V<.25),cal.reason='weak_reference';return;end
if any(cal.residual_max_V>2e-3),cal.reason='excess_residual';return;end
if any(cal.spread_s>5e-9),cal.reason='inconsistent_blocks';return;end
if any(abs(estimate)>.75/cap.sample_rate_Hz),cal.reason='delay_out_of_range';return;end
cal.ok=true; cal.reason='valid'; cal.delay_s=estimate;
end

function ok=ismemberScalar(value,allowed)
% 元数据不符时返回拒发原因，避免向执行端泄漏非法校准量。
ok=isnumeric(value) && isscalar(value) && ismember(value,allowed);
end
