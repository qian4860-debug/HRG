function [p,m,tag]=case95_af1g(branch,temperature,slope,signRate,seed)
% 生成连续读出同表头工况，三条链共用温度、速率和噪声种子。
% Mode 1, N200, head and 16-bit drive frozen across readout arms.
if nargin<1, branch=1; end
if nargin<2, temperature=25; end
if nargin<3, slope=0; end
if nargin<4, signRate=0; end
if nargin<5, seed=95010; end
assert(ismember(branch,1:3));
m='WA95_Mode1_AF1G_N200';
tags=["AF1G_4bit_EF2","mypipe2217_PCM20","mypipe2255_PCM18"];
tag=tags(branch);
p=base91(1,'elec',1,temperature,22.5,signRate,seed,.05,1,slope,-.17,0,0);
% Recompute the #91 N200 clock correction against the Mode 1 phase trim.
timing=case91(200,2,0); old=base91(2,'elec',1,25,22.5,0,10100,.05,1,0,-.17,0,0);
for name={'fs','Ts','frame','splitCal','slopeCal','decay','area','tau91','n91',...
        'repole','alphaA','alphaB','betaA','betaB'}
    p.(name{1})=timing.(name{1});
end
p.phiTrim=p.phiTrim+(timing.phiTrim-old.phiTrim);
p.eqLead=1; p.apLead=1; p.lead=1;
% AF1G input noise is a sensitivity assumption only. PCM noise and effective
% bits are frozen #94 post-CIC proxies, not two new AMS characterization runs.
noise=[11e-6 5.27e-6 14.68e-6]; bits=[4 20 18]; delays=[18 5 5];
p.adcRms=noise(branch); p.readBits=bits(branch);
p.feedbackDelay=delays(branch); p.useSigma=double(branch==1);
end
