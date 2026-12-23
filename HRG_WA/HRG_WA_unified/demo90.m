function out=demo90()
% 第90号快速实景演示脚本：
%   1) 调用 review90() 复核全仓 74 份 SLX 零总线严审、58 路整机 0 离散差与五大路线实测证据；
%   2) 在未训练盲留奇角 39.375 deg 实时仿真 58 路整机 WA90_Nav_NonMux.slx 并逐帧对拍 replay90.m。
root=fileparts(mfilename('fullpath'));
project=fileparts(root);
addpath(genpath(root));
summary=review90();

fits=jsondecode(fileread(fullfile(root,'tests','fit90.json')));
cal=calibrate90_two_temp('elec',fullfile(root,'tests','cal89.csv'));
tdir=fullfile(tempdir,'wa90_demo_cache');if ~isfolder(tdir),mkdir(tdir);end
Simulink.fileGenControl('set','CacheFolder',tdir,'CodeGenFolder',tdir);

mn='WA90_Nav_NonMux';
load_system(fullfile(root,'final',[mn '.slx']));cl=onCleanup(@()close_system(mn,0));
p=params87(7,2);
p.frames=3740;p.tempC=25;p.betaDeg=39.375;p.omega=0;p.E0=1;p.seedOffset=9090;
p.skewA=0;p.skewB=0;p.fixA=cal.fixA;p.fixB=cal.fixB;p.align=cal.align;p.predict=0;
p.txA=cal.txA;p.txB=cal.txB;
p.alphaA=cal.alphaA;p.betaA=cal.betaA;p.alphaB=cal.alphaB;p.betaB=cal.betaB;p.repole=cal.repole;
p.fcA0=cal.fcA0;p.gA0=cal.gA0;p.tcA=cal.tcA;p.fcB0=cal.fcB0;p.gB0=cal.gB0;p.tcB=cal.tcB;
p.dynEq=1;p.phiTrim=fits(2).phiTrim;p.tSlope=-0.17;
y=sim(input90(mn,p,2));v=y.yout;assert(v.numElements==58);
cKeys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A cvGain cvLag cvValid temp86 q86 common86 thermalOK ap86 uE86 phase86');
nKeys=strsplit('df ready angle_corr rate80 rate480 refUsed angleValid dirValid epoch angle_rad direction accepted eventCode bound_rad blank cmHealthy cmReason U86 boundOK residual86 reason86 jointFault cautionHold bias probeCode cmValid common domain witnessCV witnessW3');
r=struct('t',(0:p.frames)'/1700);
for k=1:28,r.(cKeys{k})=double(v.getElement(k).Values.Data(:));end
[o,~]=replay90(r,project,2,fits,0);
contN={'df','angle_corr','rate80','rate480','angle_rad','bound_rad','U86','residual86','bias','common','witnessCV','witnessW3'};
discDiff=0;contMax=0;
for k=1:30
    e=abs(double(v.getElement(28+k).Values.Data(:))-double(o.(nKeys{k})(:)));
    if ismember(nKeys{k},contN),contMax=max(contMax,max(e));else,discDiff=discDiff+nnz(e);end
end
Is=r.t>1.2+1e-12 & r.t<=2.2+1e-12;ts=r.t(Is)-mean(r.t(Is));
zeroBlind=1e6*(ts'*o.angle_corr(Is))/(ts'*ts);
fprintf('DEMO90 live 58-port blind 39.375 deg: zero=%+.3f urad/s, falseStatic=%d, discDiff=%d, contMax=%.2e\n', ...
    zeroBlind, nnz(o.direction(Is)~=0), discDiff, contMax);
out=struct('summary',summary,'demoBlindZero_urad_s',zeroBlind,'demoDiscDiff',discDiff,'demoContMax',contMax);
end
