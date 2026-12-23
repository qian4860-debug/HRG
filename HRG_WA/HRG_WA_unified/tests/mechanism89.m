function M=mechanism89(dest)
% 只用于评分。共同相位适用于对称或已做等占空交换的通路，禁止用该近似校准非对称固定端。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
T=readtable(fullfile(dest,'nav89.csv'));T=T(T.omega==0,:);
S=readtable(fullfile(dest,'probe89_spectrum.csv'),'TextType','string');
S=S(S.Hz==6800 & S.temp==25,:);val=complex(S.realH,S.imagH);
s0=mean(val(S.key=="sym"));base=T(T.id==1,:);
rows={};
for id=[2 3 4 5 6 7 14 15 16 17 18 38]
    z=T(T.id==id,:);[p,name]=case89(id,0);
    epsRx=0;
    if id==6,epsRx=angle(mean(val(S.key=="pole"))/s0);end
    if ismember(id,[7 38]),epsRx=angle(mean(val(S.key=="elec"))/s0);end
    extra=p.equal*(1-p.predict)*3;
    epsLoop=(2*(p.prl-.25)-extra)*2*pi*z.detune/1700;
    predicted=-1e6*p.quad*z.meanS3*sin(epsRx+epsLoop)/(2*p.B);
    actual=z.mechanical-base.mechanical;
    rows{end+1}=struct('id',id,'name',string(name),'s3',z.meanS3,...
        'df_Hz',z.detune,'rx_mrad',epsRx*1000,'timing_mrad',epsLoop*1000,...
        'predicted',predicted,'deltaMech',actual,'residual',actual-predicted,...
        'deltaNav',z.corrected-base.corrected); %#ok<AGROW>
end
M=struct2table([rows{:}]);writetable(M,fullfile(dest,'mechanism89.csv'));
end
