function c=thermo86_params(mode)
% 模式号沿用 #85B。全部为冻结设计值，不向观测器传表头实例或试验真值。
assert(isscalar(mode) && ismember(mode,1:3));
c.fs=1700;c.N=170;c.f0=6800;c.fsADC=5440000;c.df25=.2;c.slope=-.17;
c.split=.05;c.axis=.37;c.nominalLoss=pi*6800/30000;c.agc=42;c.capture=5;
c.fcv=20000;c.rtc=.002;
% 历史 #85B 名义 Q 三个温区的粗略频率牵引拟合。仅限相同 Cc、去直通与 PRL 配置。
offset=[-.20 -.04 .12]*1e-3;stretch=[-270 -40 -70]*1e-6;
c.pull0=offset(mode);c.pull1=stretch(mode);c.radialNom=.7156;
c.extraLoss=.004;  % 先验等效电损，辨识结果只能解释为有效 Q
end
