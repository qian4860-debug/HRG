function p=piezoHeadPara()
% 第83号五电极表头。COM 是理想回流端，组电容以每组对 COM 为单位。
% 除标称表头规格以外均为试验假设。机械位移归一到 10 pC，速度再除以标称角频率。
p.f0=6800; p.Q=30000; p.B=.277; p.omega=0; p.splitHz=.05;
p.modalAxis=.37; p.dampingAxis=-.23; p.dampingHalfDiff=0;
p.betaDeg=10.6; p.tempC=25; p.dfHz=0; p.tempSlope=-25e-6;
p.cp=720e-12; p.cc=0; p.g0=1e-10; p.rOn=10; p.rRead=1000;
p.tauBleed=2e-6; p.tauDrive=2e-6; p.driveGain=20;
p.b=1.1e-6; p.q0=1e-11; p.aafHz=20000;
p.fs=5440000; p.Ts=1/p.fs; p.frame=3200; p.frames=6;
p.stepDiv=4; p.noiseAccelX=0; p.noiseAccelY=0;
p.thermalRMS=0; p.measuredGainXX=1; p.measuredGainXY=0;
p.measuredGainYX=0; p.measuredGainYY=1;
p.adcErrorX=0; p.adcErrorY=0; p.afeNoiseX=0; p.afeNoiseY=0;
p.energyBW=10; p.quadBW=4;
end
