function [p,m,label]=case91(n,id,j)
% n = 每个载波周期的转换拍数。每帧始终四周。标定只读旧 C/V 文件和独立自由衰减估计。
m=sprintf('WA91_M2_N%d',n);root=fileparts(mfilename('fullpath'));
R=readtable(fullfile(root,'ring91.csv'));assert(all(R.seed(1:3)==9100));
T=25;rate=0;beta=22.5;seed=10100;split=.05;tslope=-.17;
lead=0;tau=20e-9;calTau=tau;unit=2;
switch id
    case 1,label="legacyPhase";
    case 2,label="retimed";
    case {3,4,5,6,7,8,9,10,11}
        angles=[45 39.375 84.375 2.8125 19.6875 36.5625 53.4375 70.3125 87.1875];
        beta=angles(id-2);label="angle";seed=10100+id;
    case 12,tau=100e-9;label="slowUnknown";
    case 13,tau=100e-9;calTau=tau;label="slowKnown";
    case {14,15},T=-40+125*(id-14);label="temperature";
    case {16,17,18,19,20,21,22,23,24,25,26,27}
        a=[-30 20;60 -20;25 .15];k=floor((id-16)/4)+1;lead=mod(id,4);
        T=a(k,1);rate=a(k,2);seed=10200+k;label="ramp"+k+"_"+lead;
    case {28,29,30,31}
        split=.1;seed=10300;unit=1;label="wideMeasured";
        if id>=30,beta=45;end
        if mod(id,2)==0,unit=2;label="wideWrong";end
    case {32,33}
        tslope=-.14;T=55;seed=10400;label="slopeWrong";
        if id==33,unit=3;label="slopeMeasured";end
    case 34,seed=10500;label="replicate";
    case 35,label="matchedNoise"; % 单拍噪声按相同每Hz功率谱密度缩放
    otherwise,error('Unknown case');
end
p=base91(2,'elec',1,T,beta,j,seed,split,1,rate,tslope,0,0);
p.fs=n*p.f0;p.Ts=1/p.fs;p.frame=n*4;
p.splitCal=R.estSplit_mHz(unit)/1000;p.slopeCal=R.estSlope(unit);
p.lead=double(lead~=0);p.eqLead=double(bitand(lead,1)>0);p.apLead=double(bitand(lead,2)>0);
p.decay=exp(-p.Ts/tau);p.area=(tau/p.Ts)*(1-p.decay);
p.tau91=tau;p.n91=n;
if id==35
    p.adcRms=p.adcRms*sqrt(n/800);p.thermalRMS=p.thermalRMS*sqrt(n/800);
end
% 迁移 #90 同一驱检时标，补偿半拍变化和一阶 DAC 保持区间平均响应。
if id~=1
    w=2*pi/n;a=exp(-p.Ts/calTau);b=calTau/p.Ts*(1-a);q=exp(-1i*w);
    p.phiTrim=p.phiTrim+.5*(w-2*pi/800)-angle(1-b+b*(1-a)*q/(1-a*q));
end
p.repole=exp(-2*pi*20000*p.Ts);
for ch='AB'
    a=exp(-2*pi*p.(['fc' ch '0'])*p.Ts);
    val=(1-p.repole)/(p.(['g' ch '0'])*(1-a));
    p.(['alpha' ch])=val;p.(['beta' ch])=-val*a;
end
end
