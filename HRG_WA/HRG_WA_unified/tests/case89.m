function [p,name,m]=case89(id,signum,cal)
% 独立调参。台架参数只按样件号与标定温度取值，不从机械量或导航结果拟合。
% 各行依次为样件、补偿、帧通路、交换、箱温、标定温度、初角、种子偏移。
if nargin<3,cal=fullfile(fileparts(mfilename('fullpath')),'cal89.csv');end
m='WA89_NonMux_Joint';
spec={
'sym' 'off' 'direct' 0 25 25 22.5 0
'sym' 'off' 'H' 0 25 25 22.5 0
'sym' 'off' 'predict' 0 25 25 22.5 0
'sym' 'off' 'lead' 0 25 25 22.5 0
'sym' 'off' 'twice' 0 25 25 22.5 0
'pole' 'off' 'predict' 1 25 25 22.5 0
'elec' 'off' 'predict' 1 25 25 22.5 0
'elec' 'off' 'direct' 0 25 25 22.5 0
'pole' 'off' 'direct' 0 25 25 22.5 0
'pole' 'rx' 'direct' 0 25 25 22.5 0
'elec' 'tx' 'direct' 0 25 25 22.5 0
'elec' 'rx' 'direct' 0 25 25 22.5 0
'elec' 'joint' 'direct' 0 25 25 22.5 0
'elec' 'joint' 'H' 0 25 25 22.5 0
'elec' 'joint' 'predict' 0 25 25 22.5 0
'elec' 'joint' 'lead' 0 25 25 22.5 0
'elec' 'joint' 'predict' 1 25 25 22.5 0
'elec' 'joint' 'lead' 1 25 25 22.5 0
'skew' 'unclocked' 'direct' 0 25 25 22.5 0
'skew' 'joint' 'direct' 0 25 25 22.5 0
'elec' 'joint' 'direct' 0 -40 25 22.5 0
'elec' 'joint' 'direct' 0 85 25 22.5 0
'elec' 'joint' 'direct' 0 -40 -40 22.5 0
'elec' 'joint' 'direct' 0 85 85 22.5 0
'elec' 'joint' 'direct' 0 25 25 22.5 1000
'electrode' 'joint' 'direct' 0 25 25 22.5 0
'elec' 'joint' 'direct' 0 25 25 0 0
'elec' 'joint' 'direct' 0 25 25 11.25 0
'elec' 'joint' 'direct' 0 25 25 33.75 0
'elec' 'joint' 'direct' 0 25 25 45 0
'elec' 'joint' 'direct' 0 25 25 56.25 0
'elec' 'joint' 'direct' 0 25 25 67.5 0
'elec' 'joint' 'direct' 0 25 25 78.75 0
'sym' 'off' 'direct' 0 -40 25 22.5 0
'sym' 'off' 'direct' 0 85 25 22.5 0
% 补充对照。单音及仅相对响应，隐蔽源漂移，七个角度的匹配基线。
'elec' 'single' 'direct' 0 25 25 22.5 0
'skew' 'single' 'direct' 0 25 25 22.5 0
'elec' 'relative' 'direct' 0 25 25 22.5 0
'elec' 'hidden' 'direct' 0 25 25 22.5 0
'sym' 'off' 'direct' 0 25 25 0 0
'sym' 'off' 'direct' 0 25 25 11.25 0
'sym' 'off' 'direct' 0 25 25 33.75 0
'sym' 'off' 'direct' 0 25 25 45 0
'sym' 'off' 'direct' 0 25 25 56.25 0
'sym' 'off' 'direct' 0 25 25 67.5 0
'sym' 'off' 'direct' 0 25 25 78.75 0
};
assert(ismember(signum,-1:1));[key,eq,path,swap,T,Tcal,beta,seed]=spec{id,:};
name=sprintf('%s_%s_%s_x%d_T%d_C%d_b%g_s%d',key,eq,path,swap,T,Tcal,beta,seed);
p=params87(0,2);p.skewA=0;p.skewB=0;
switch key
    case 'pole',p.pa=18500;p.pb=21500;
    case {'elec','skew','electrode'}
        p=params87(7,2);
        if strcmp(key,'electrode'),p=params87(1,2);key='elec';end
        p.skewA=0;p.skewB=2*strcmp(key,'skew');
end
p.frames=3400;p.tempC=T;p.betaDeg=beta;p.omega=signum*1e-5;p.seedOffset=seed;
p.cross=swap;p.equal=double(~strcmp(path,'direct'));
p.predict=double(ismember(path,{'predict','twice'}));
p.prl=.25+1.5*ismember(path,{'lead','twice'});
p.fixA=0;p.fixB=0;p.align=0;
p.alphaA=1;p.alphaB=1;p.betaA=0;p.betaB=0;p.repole=0;p.txA=1;p.txB=1;
if strcmp(eq,'off'),return;end
C=readtable(cal,'TextType','string');z=C(C.key==key & C.temp==Tcal,:);
assert(height(z)==1 && z.ok==1,'Missing or rejected calibration');
if ~strcmp(eq,'rx')
    assert(all([z.dA z.dB]>.8 & [z.dA z.dB]<1.2));
    p.txA=1/z.dA;p.txB=1/z.dB;
end
if strcmp(eq,'tx'),return;end
% 保留旧全通和幅值导频预期的标称热趋势。Tcal 仅为隔离台架温点。
R=1+.002*(Tcal-25);p.repole=exp(-2*pi*20000*p.Ts/R);
% 补充试验为单音法单独开放6800 Hz数据。共享相同发射回读和实数滤波结构。
if ismember(eq,{'single','relative'})
    L=readtable(fullfile(fileparts(cal),'probe89_spectrum.csv'),'TextType','string');
    L=sortrows(L(L.key==key & L.temp==Tcal & L.Hz==6800,:),'channel');
    assert(isequal(L.channel,["A";"B"]));
    H=complex(L.realH,L.imagH);w=2*pi*6800*p.Ts;q=exp(-1i*w);
    target=R*(1-p.repole)*q^5/(1-p.repole*q);
    if strcmp(eq,'relative'),target=mean(H);end
    b=target./H*(1-p.repole*q);b1=-imag(b)/sin(w);b0=real(b)-b1*cos(w);
    p.alphaA=b0(1);p.betaA=b1(1);p.alphaB=b0(2);p.betaB=b1(2);return
end
if strcmp(eq,'hidden'),z.gA=z.gA*1.01;end
for channel='AB'
    f=z.(['fc' channel]);G=z.(['g' channel]);assert(f>12000 && f<32000 && G>.65 && G<1.4);
    a=exp(-2*pi*f*p.Ts);b=(R/G)*(1-p.repole)/(1-a);
    p.(['alpha' channel])=b;p.(['beta' channel])=-b*a;
end
if ~strcmp(eq,'unclocked')
    lag=[z.delayA z.delayB];assert(all(ismember(lag,5:7)));
    p.align=max(lag)-5;p.fixA=max(lag)-lag(1);p.fixB=max(lag)-lag(2);
end
end
