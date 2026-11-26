function [c,compositionError]=aperture_config(root,bits,beta,speed,offset)
% 使用原表头感测状态方程生成物理孔径偏移。offset 单位为 1/8 ADC 采样周期。
% 只将 ADC 前观测矩阵的对应行推进到各自采样点，数字 I/Q 标定、驱动和时钟仍取名义配置。
arguments
    root (1,:) char
    bits (1,1) double {mustBeMember(bits,[12 16])}
    beta (1,1) double
    speed (1,1) double
    offset (1,2) double {mustBeInteger,mustBeNonnegative}
end
assert(all(offset<=7),'每个采样点必须仍在原感测拍内。');
addpath(fullfile(root,'research','three_mode_split_20261113'));
extra=struct('Cs',720e-12,'bleed_R',1/(720e-12/2e-6-1e-10),'dac_bits',14,'adc_span',2);
config=@(e)three_mode_split_config('tdm_shared',speed/1000,.05,beta,.24,bits,e);
c=config(extra); c.periodicCarrier=true; c.logDecimation=1;
gain=8; if bits==12, gain=10; end
relative=gain/8; c.portSenseMap=relative*c.portSenseMap;
c.pickoff=c.portSenseMap*c.portCV; c.detect=c.detect/relative;
c.gain_check.detector_V_per_normalized_charge=c.gain_check.detector_V_per_normalized_charge*relative;
compositionError=0;
if any(offset)
    % 以相同连续时间参数精确离散到 1/8 拍。只用该配置的感测状态转移矩阵，
    % 正常感测段关闭 DAC，输入项为零；有效窗末拍的正偏移小于一拍，仍在接通段内。
    extra.fs=8/c.Ts; fine=config(extra);
    assert(abs(8*fine.Ts/c.Ts-1)<1e-12);
    compositionError=norm(fine.As^8-c.As,'fro')/norm(c.As,'fro');
    assert(compositionError<1e-12,'八次细步必须还原一个名义感测步。');
    for axis=1:2
        if offset(axis)>0, c.pickoff(axis,:)=c.pickoff(axis,:)*fine.As^offset(axis); end
    end
end
end
