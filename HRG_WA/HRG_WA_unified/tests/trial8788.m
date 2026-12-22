function [p,mode,m,shared,code]=trial8788(j,id)
% 直通与逐帧核对，双链/单链同源静态消融，角域与异温抽样，低速正反成对。
if id<0
    sel=[0 5 10];code=sel(-id);frames=40;
elseif id<=11
    code=id;frames=204;
elseif id<=14
    code=0;frames=204;
elseif id>=20 && id<60
    sel=[1 5 6 7 8];code=sel(1+floor((id-20)/8));frames=136;
elseif id>=60 && id<66
    sel=[1 5 6];code=sel(1+floor((id-60)/2));frames=340;
elseif id>=70 && id<85
    sel=[0 1 5 6 10];code=sel(1+floor((id-70)/3));frames=3400;
elseif id>=120 && id<=128
    assert(j==2 || j==8);code=8;frames=3400;
    if id==125,code=6;end
elseif id>=110 && id<=115
    assert(ismember(j,[2 3 6 7 8]));code=8;if id>=113,code=6;end
    frames=3400;
elseif id>=100 && id<=105
    assert(j>=6);codes=[0 1 5 6 10 5];code=codes(id-99);frames=204;
elseif id>=90 && id<=95
    code=5;frames=204;
else
    error('unknown trial');
end
[p,mode,m,shared]=case8788(j,code);p.frames=frames;
if isfield(p,'level') && (id==-1 || (id>=100 && id<=105)),p.level=1;end
if id<0
    p.thermalRMS=0;p.adcRms=0;
elseif id==12
    p.role=double(~shared && mode~=3);p.cross=double(~shared);
elseif id==13
    p.taper=0;
elseif id==14
    p.equal=1;
elseif id>=20 && id<60
    p.betaDeg=mod(id-20,8)*11.25;
elseif id>=60 && id<66
    p.tempC=-40+125*mod(id,2);
elseif id>=70 && id<85
    p.omega=(mod(id-70,3)-1)*1e-5;
elseif id>=120
    % 在 M2 以同一角度、同一随机序列逐项撤去电子失配。只测静止，不与三联组混算。
    code=id;
    if ~ismember(id,[122 126 128]),p.gA=1;p.gB=1;end
    if ~ismember(id,[123 128]),p.pa=2e4;p.pb=2e4;end
    if ~ismember(id,[124 126 127 128]),p.dA=1;p.dB=1;end
    if id==120,p.cross=0;end
    if id==125,p.stageX=p.refX;p.stageY=p.refY;end
    if id==127,p.equal=0;end
    if id==128,p.binary=1;end
elseif id>=110
    p.omega=(mod(id-110,3)-1)*1e-5;
    if id>=113
        % 仅作可独立标定时的驱动级调节上限。共享版没有物理换向，必须按固定检测端取比。
        code=15;
        p.stageX=p.refX;p.stageY=p.refY;
        if shared
            if mode==2
                p.refX=sqrt(1.01/.99);p.refY=1/p.refX;
                p.stageX=sqrt(.97/1.03);p.stageY=1/p.stageX;
            end
            p.stageX=p.stageX/1.04;p.stageY=p.stageY/.96;
        end
    end
elseif id>=100
    if id==105,p.qinj=1e-12;end
elseif id>=90
    q=[.01 .1 1 10 0 0];ohm=[10 10 10 10 50 100];
    p.qinj=q(id-89)*1e-12;p.ron=ohm(id-89)*[1 1];
end
end
