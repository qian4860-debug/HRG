function a=afe91(p)
a=afeConvPara();n=p.frame/4;assert(ismember(n,[200 256 800]) && p.fs==6800*n);
a.fs=p.fs;a.Ts=p.Ts;a.frame=p.frame;a.bitsDAC=16;a.driveEnd=n;
a.bleedEnd=3*n/2;a.readEnd=7*n/2;a.validStart=5*n/2;
end
