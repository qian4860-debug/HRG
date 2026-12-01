function c=adc55_config(bits,beta,rate,arm,rep,project,duration,physicalSplitHz)
% rate 单位 mrad/s。两路 THX2024 后前置增益同时改变，数字解调逆增益同步调整。
arguments
    bits (1,1) double {mustBeMember(bits,[12 16])}
    beta (1,1) double
    rate (1,1) double
    arm (1,1) string {mustBeMember(arm,["clean","noise","dither","both"])}
    rep (1,1) double {mustBeMember(rep,[1 2 3])}
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    duration (1,1) double=.24
    physicalSplitHz (1,1) double {mustBeFinite}=.05
end
addpath(fullfile(project,'research','three_mode_split_20261113'));
noiseSeeds=[167 10177 20177]; offsets=[0 10007 20011];
gain=8;if bits==12, gain=10;end
% 输入折算噪声按增益换算至ADC脚；抖动则按当前转换器自己的 LSB 设置。
extra=struct('Cs',720e-12,'bleed_R',1/(720e-12/2e-6-1e-10),'dac_bits',14,'adc_span',2, ...
    'adc_noise_rms',gain*10e-6*ismember(arm,["noise","both"]), ...
    'adc_dither_lsb_rms',0.5*ismember(arm,["dither","both"]), ...
    'noise_seed',noiseSeeds(rep),'adc_dither_seeds',[1103515245;2246822519]+offsets(rep));
% 改频差时由表头重新生成状态方程。省略该参数沿用 50 mHz。
c=three_mode_split_config('tdm_shared',rate/1000,physicalSplitHz,beta,duration,bits,extra);
c.portSenseMap=c.portSenseMap*(gain/8);c.pickoff=c.portSenseMap*c.portCV;
c.detect=c.detect/(gain/8);
c.gain_check.detector_V_per_normalized_charge=c.gain_check.detector_V_per_normalized_charge*(gain/8);
c.periodicCarrier=true; c.logDecimation=1;
end
