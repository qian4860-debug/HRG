function p=carrier85_params()
% 第85号标称设计及实验条件。时基沿用5.44 MHz、四周期/帧。电压为 DAC 端物理伏特。
% 驱动级改为40倍以预留非复用起振裕量，须单独校核高压驱动器，尚无器件实测。
p=piezoHeadPara();p.driveGain=40;p.omega=1e-5;p.E0=0;p.cc=2e-12;
p.modalAxis=2*10.6*pi/180;p.dampingHalfDiff=.0003;p.dfHz=.2;
p.tempRate=.05;p.frames=850;p.arm=2;
p.adcRms=11e-6;p.thermalRMS=.0005;p.calError=.01;p.trim=1;
p.prl=.21405757185254826;p.seedX=3;p.seedY=2;
p.capture=5;p.agc=42;p.quad=2*pi*2;
end
