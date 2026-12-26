function p=base91(mode,key,dynEq,T,beta,sgn,seed,splitHz,E0,tRate,tSlope,cpTc,bleedAd)
% 保持与 #90 原生回放完全一致。单独读取旧台架，后续按实际采样周期重新离散。
    root=fileparts(which('calibrate90_two_temp'));
    fits=jsondecode(fileread(fullfile(root,'fit90.json')));
    calElec=calibrate90_two_temp("elec",fullfile(root,'cal89.csv'));
    calSkew=calibrate90_two_temp("skew",fullfile(root,'cal89.csv'));
    p=params87(0,mode);
    if strcmp(key,'elec') || strcmp(key,'skew')
        p=params87(7,mode);
    end
    p.frames=3740; % 2.2 s: 同时考核 (1,2] s 与稳态 (1.2, 2.2] s
    p.tempC=T;p.betaDeg=beta;p.omega=sgn*1e-5;p.seedOffset=seed;
    p.splitHz=splitHz;p.E0=E0;p.tempRate=tRate;p.tSlope=tSlope;
    p.cpTc=cpTc;p.bleedAdapt=bleedAd;
    p.cross=0;p.role=0;p.equal=0;p.predict=0;
    p.skewA=0;p.skewB=2*strcmp(key,'skew');
    p.fixA=0;p.fixB=0;p.align=0;
    p.alphaA=1;p.alphaB=1;p.betaA=0;p.betaB=0;p.repole=0;p.txA=1;p.txB=1;
    p.fcA0=20000;p.gA0=1;p.tcA=0.002;p.fcB0=20000;p.gB0=1;p.tcB=0.002;
    p.dynEq=dynEq;
    p.phiTrim=fits(mode).phiTrim;
    p.xAB=0;p.xBA=0;p.m11=1;p.m12=0;p.m21=0;p.m22=1;
    if strcmp(key,'elec') || strcmp(key,'skew')
        cal=calElec;if strcmp(key,'skew'),cal=calSkew;end
        p.txA=cal.txA;p.txB=cal.txB;
        p.align=cal.align;p.fixA=cal.fixA;p.fixB=cal.fixB;
        p.alphaA=cal.alphaA;p.betaA=cal.betaA;p.alphaB=cal.alphaB;p.betaB=cal.betaB;p.repole=cal.repole;
        p.fcA0=cal.fcA0;p.gA0=cal.gA0;p.tcA=cal.tcA;
        p.fcB0=cal.fcB0;p.gB0=cal.gB0;p.tcB=cal.tcB;
    end
end
