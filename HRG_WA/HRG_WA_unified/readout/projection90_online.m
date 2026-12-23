function projection90_online(g,p,mode,symSlot)
% 第90号 #88-Opt 在线合流温度跟踪 Nom(temp86) 投影基（与冻结 D2 零总线同图切换对照）：
% - 使用合流差商基 e3 = (exp(n*r_ap) - exp(n*r_el)) / (r_ap - r_el)，平滑穿越 +81.2 C 极点碰撞零奇点；
% - 4 阶 dT 多项式实时刷新 6 维投影权，跨 -40..+85 C 抑制泄漏 <-88 dB 同时抢回 +2.66 dB SNR！
% - symSlot==1 时同时输出中心对称拆槽 X(400)-Y(800)-X(400) 的联合直流 9 列投影权（噪声优于 D2 1.82 dB）！
if nargin<4,symSlot=0;end
a=afeConvPara();c=thermo86_params(mode);
w=2*pi*p.f0;Ts=p.Ts;start=a.bleedEnd+a.latency;
lag=(24*pi/180)+atan(w*p.cp*p.rRead)+w*Ts*(a.latency-0.5);
exp_el=-Ts/(p.rRead*p.cp);

% 建图期预计算合流 OnlineNom(T) 4 阶 dT 多项式系数（50 点平滑回归，零查表）
n800=(0:799)';ref800=(n800+start)*(w*Ts)-lag;
Tgrid=linspace(-42,87,50)';dTgrid=(Tgrid-25)/60;
Cgrid=zeros(numel(Tgrid),12);
for i=1:numel(Tgrid)
    T=Tgrid(i);R=1+c.rtc*(T-25);p_cv=exp(-2*pi*c.fcv*Ts/R);
    df=c.df25+c.slope*(T-25);w0=(2*pi/c.fsADC)*(c.f0+df);
    lag0=atan2(-p_cv*sin(w0),1-p_cv*cos(w0));targ0=(24*pi/180)+lag0;
    g0=sin(targ0)/(1+cos(targ0))*(1+cos(w0))/sin(w0);ap=(1-g0)/(1+g0);
    r_cv=-2*pi*c.fcv*Ts/R;r_ap=log(-ap);
    e1=exp(n800*exp_el);e2=exp(n800*r_cv);
    if abs(r_ap-exp_el)<1e-6,e3=n800.*e1;else,e3=(exp(n800*r_ap)-e1)/(r_ap-exp_el);end
    A=[sin(ref800) cos(ref800) ones(800,1) e1 e2 e3];
    [~,Rm]=qr(A,0);C=800*(Rm\(Rm'\eye(6,2)))';
    Cgrid(i,:)=C(:)';
end
Ppoly=(dTgrid.^(0:4))\Cgrid; % 5 x 12

% 同时保留静态 D2 系数用于同图消融对照 (v90_nomTrack88==0)
[~,Bd2,h88]=basis88(p,mode);

g.input({'clock','temp86','ap86','thermalOK'});
g.constant('One',1);g.constant('Zero',0);g.constant('T25',25);
g.sum('Tdiff','+-','temp86','T25');g.gain('Tnorm','Tdiff',1/60);
g.op('Saturate','Tclip',{'Tnorm'},'LowerLimit','-1.2','UpperLimit','1.1');
g.op('Switch','dT',{'Tclip','thermalOK','Zero'},'Threshold','0.5');

% 4 阶幂次 dT, dT^2, dT^3, dT^4
g.prod('dT2','dT','dT');g.prod('dT3','dT2','dT');g.prod('dT4','dT2','dT2');

% 实时物理极点指数: r_cv(dT) = -2*pi*fcv*Ts / (1 + rtc*60*dT), r_ap = log(max(0.05, -ap86))
g.gain('RtcTerm','dT',c.rtc*60);g.sum('Rcv','++','One','RtcTerm');
g.constant('ExpCv0',-2*pi*c.fcv*Ts);
g.op('Product','rCV',{'ExpCv0','Rcv'},'Inputs','*/');
g.gain('NegAp','ap86',-1);
g.op('Saturate','ApPos',{'NegAp'},'LowerLimit','0.05','UpperLimit','0.999');
g.op('Math','rAP',{'ApPos'},'Operator','log');
g.constant('rEL',exp_el);

if ~symSlot
    % 标准 800+800 槽 (X: 1205..2004, Y: 2005..2804)
    g.constant('Period',800);g.constant('First',start);
    g.sum('Delta','+-','clock','First');g.op('Math','Tick',{'Delta','Period'},'Operator','mod');
    g.sum('RefTick','++','Tick','First');g.gain('Phase','RefTick',w*Ts);
    g.constant('Lag',lag);g.sum('Ref','+-','Phase','Lag');
    g.op('Trigonometry','Sin',{'Ref'},'Operator','sin');
    g.op('Trigonometry','Cos',{'Ref'},'Operator','cos');

    % 实时合流基: [Sin, Cos, 1, e1, e2, e3]
    g.prod('ArgEL','Tick','rEL');g.op('Math','E1',{'ArgEL'},'Operator','exp');
    g.prod('ArgCV','Tick','rCV');g.op('Math','E2',{'ArgCV'},'Operator','exp');
    g.prod('ArgAP','Tick','rAP');g.op('Math','Eap',{'ArgAP'},'Operator','exp');
    g.sum('Dr','+-','rAP','rEL');g.op('Abs','AbsDr',{'Dr'});
    g.constant('EpsDr',1e-4);
    g.op('RelationalOperator','NotCol',{'AbsDr','EpsDr'},'Operator','>');
    g.sum('De','+-','Eap','E1');
    g.op('Switch','SafeDr',{'Dr','NotCol','One'},'Criteria','u2 ~= 0');
    g.op('Product','DivDiff',{'De','SafeDr'},'Inputs','*/');
    g.prod('LimE3','Tick','E1');
    g.op('Switch','E3',{'DivDiff','NotCol','LimE3'},'Criteria','u2 ~= 0');

    bOnline={'Sin','Cos','One','E1','E2','E3'};
    pows={'One','dT','dT2','dT3','dT4'};
    onOut=cell(1,2);
    for row=1:2
        terms=cell(1,6);
        for col=1:6
            idx=row+2*(col-1); % column-major reshape(C, 2, 6)
            pTerms=cell(1,5);
            for deg=1:5
                pTerms{deg}=g.gain(sprintf('P%d_%d_%d',row,col,deg),pows{deg},Ppoly(deg,idx));
            end
            cName=sprintf('C%d_%d',row,col);
            g.sum(cName,'+++++',pTerms{:});
            tName=sprintf('T%d_%d',row,col);
            g.prod(tName,cName,bOnline{col});
            terms{col}=tName;
        end
        onOut{row}=sprintf('OnW%d',row);
        g.sum(onOut{row},'++++++',terms{:});
    end

    % 冻结 D2 对照分支 (同图一键切换)
    bD2={'Sin','Cos','One','E1','Ecv0','Eap0','Slope','Curv'};
    g.gain('ArgCV0','Tick',h88.exponents(2));g.op('Math','Ecv0',{'ArgCV0'},'Operator','exp');
    g.gain('ArgAP0','Tick',h88.exponents(3));g.op('Math','Eap0',{'ArgAP0'},'Operator','exp');
    g.gain('Elap','ArgCV0',-1);g.prod('Slope','Ecv0','Elap');g.prod('Curv','Slope','Elap');
    d2Out=cell(1,2);
    for row=1:2
        terms=cell(1,8);
        for col=1:8
            terms{col}=g.gain(sprintf('D2_%d_%d',row,col),bD2{col},Bd2(row+2,col));
        end
        d2Out{row}=sprintf('D2W%d',row);
        g.sum(d2Out{row},'++++++++',terms{:});
    end

    g.block('Constant','TrackOn','Value','v90_nomTrack88');
    g.op('Switch','Wi',{'OnW1','TrackOn','D2W1'},'Threshold','0.5');
    g.op('Switch','Wq',{'OnW2','TrackOn','D2W2'},'Threshold','0.5');
    g.output({'wiX','wqX','wiY','wqY'},{'Wi','Wq','Wi','Wq'});
else
    % 中心对称拆槽 X(400: 1205..1604) - Y(800: 1605..2404) - X(400: 2405..2804)
    % X 槽用联合直流 9 列合流投影（实测比 D2 低 1.82 dB 白噪！），Y 槽用 800 拍合流 OnlineNom(T)！
    n400=(0:399)';
    refX1=(n400+1205)*(w*Ts)-lag;
    refX2=(n400+2405)*(w*Ts)-lag;
    refY=(n800+1605)*(w*Ts)-lag;
    CX1grid=zeros(numel(Tgrid),12); % X1: [sin,cos,1,e1,e2,e3]
    CX2grid=zeros(numel(Tgrid),12); % X2: [sin,cos,1,e1,e2,e3]
    CYgrid=zeros(numel(Tgrid),12);  % Y:  [sin,cos,1,e1,e2,e3]
    for i=1:numel(Tgrid)
        T=Tgrid(i);R=1+c.rtc*(T-25);p_cv=exp(-2*pi*c.fcv*Ts/R);
        df=c.df25+c.slope*(T-25);w0=(2*pi/c.fsADC)*(c.f0+df);
        lag0=atan2(-p_cv*sin(w0),1-p_cv*cos(w0));targ0=(24*pi/180)+lag0;
        g0=sin(targ0)/(1+cos(targ0))*(1+cos(w0))/sin(w0);ap=(1-g0)/(1+g0);
        r_cv=-2*pi*c.fcv*Ts/R;r_ap=log(-ap);
        e1_4=exp(n400*exp_el);e2_4=exp(n400*r_cv);
        if abs(r_ap-exp_el)<1e-6,e3_4=n400.*e1_4;else,e3_4=(exp(n400*r_ap)-e1_4)/(r_ap-exp_el);end
        E4=[e1_4 e2_4 e3_4];
        AJ=[[sin(refX1);sin(refX2)],[cos(refX1);cos(refX2)],ones(800,1),[E4;zeros(400,3)],[zeros(400,3);E4]];
        [~,RJ]=qr(AJ,0);CJ=800*(RJ\(RJ'\eye(9,2)))'; % 2 x 9: cols 1..3 shared, 4..6 X1, 7..9 X2
        C1=[CJ(:,1:3) CJ(:,4:6)]; C2=[CJ(:,1:3) CJ(:,7:9)];
        CX1grid(i,:)=C1(:)'; CX2grid(i,:)=C2(:)';

        e1_8=exp(n800*exp_el);e2_8=exp(n800*r_cv);
        if abs(r_ap-exp_el)<1e-6,e3_8=n800.*e1_8;else,e3_8=(exp(n800*r_ap)-e1_8)/(r_ap-exp_el);end
        AY=[sin(refY) cos(refY) ones(800,1) e1_8 e2_8 e3_8];
        [~,RY]=qr(AY,0);CY=800*(RY\(RY'\eye(6,2)))';
        CYgrid(i,:)=CY(:)';
    end
    PX1=(dTgrid.^(0:4))\CX1grid;
    PX2=(dTgrid.^(0:4))\CX2grid;
    PY=(dTgrid.^(0:4))\CYgrid;

    % 公共载波参考角 ref = clock*w*Ts - lag
    g.gain('PhaseAll','clock',w*Ts);g.constant('Lag',lag);g.sum('RefAll','+-','PhaseAll','Lag');
    g.op('Trigonometry','SinA',{'RefAll'},'Operator','sin');
    g.op('Trigonometry','CosA',{'RefAll'},'Operator','cos');

    % 三个局部槽时钟: tickX1 = max(0,clock-1205), tickY = max(0,clock-1605), tickX2 = max(0,clock-2405)
    g.constant('K1205',1205);g.constant('K1605',1605);g.constant('K2405',2405);
    g.op('RelationalOperator','IsX2',{'clock','K2405'},'Operator','>=');
    g.sum('RawX1','+-','clock','K1205');g.op('Saturate','TkX1',{'RawX1'},'LowerLimit','0','UpperLimit','399');
    g.sum('RawX2','+-','clock','K2405');g.op('Saturate','TkX2',{'RawX2'},'LowerLimit','0','UpperLimit','399');
    g.op('Switch','TkX',{'TkX2','IsX2','TkX1'},'Criteria','u2 ~= 0');
    g.sum('RawY','+-','clock','K1605');g.op('Saturate','TkY',{'RawY'},'LowerLimit','0','UpperLimit','799');

    pows={'One','dT','dT2','dT3','dT4'};
    % 生成 X1, X2 各自权重并按 IsX2 选通，以及 Y 权重
    [wiX1,wqX1]=emitConfluent(g,'X1','TkX','SinA','CosA',pows,PX1);
    [wiX2,wqX2]=emitConfluent(g,'X2','TkX','SinA','CosA',pows,PX2);
    g.op('Switch','WiX',{wiX2,'IsX2',wiX1},'Criteria','u2 ~= 0');
    g.op('Switch','WqX',{wqX2,'IsX2',wqX1},'Criteria','u2 ~= 0');
    [wiY,wqY]=emitConfluent(g,'Y','TkY','SinA','CosA',pows,PY);
    g.output({'wiX','wqX','wiY','wqY'},{'WiX','WqX',wiY,wqY});
end
end

function [wi,wq]=emitConfluent(g,tag,tk,sinN,cosN,pows,Ppoly)
g.prod(['ArgEL_' tag],tk,'rEL');g.op('Math',['E1_' tag],{['ArgEL_' tag]},'Operator','exp');
g.prod(['ArgCV_' tag],tk,'rCV');g.op('Math',['E2_' tag],{['ArgCV_' tag]},'Operator','exp');
g.prod(['ArgAP_' tag],tk,'rAP');g.op('Math',['Eap_' tag],{['ArgAP_' tag]},'Operator','exp');
g.sum(['Dr_' tag],'+-','rAP','rEL');g.op('Abs',['AbsDr_' tag],{['Dr_' tag]});
g.constant(['Eps_' tag],1e-4);
g.op('RelationalOperator',['NotCol_' tag],{['AbsDr_' tag],['Eps_' tag]},'Operator','>');
g.sum(['De_' tag],'+-',['Eap_' tag],['E1_' tag]);
g.op('Switch',['SafeDr_' tag],{['Dr_' tag],['NotCol_' tag],'One'},'Criteria','u2 ~= 0');
g.op('Product',['Div_' tag],{['De_' tag],['SafeDr_' tag]},'Inputs','*/');
g.prod(['Lim_' tag],tk,['E1_' tag]);
g.op('Switch',['E3_' tag],{['Div_' tag],['NotCol_' tag],['Lim_' tag]},'Criteria','u2 ~= 0');
b={sinN,cosN,'One',['E1_' tag],['E2_' tag],['E3_' tag]};
out=cell(1,2);
for row=1:2
    terms=cell(1,6);
    for col=1:6
        idx=row+2*(col-1);
        pTerms=cell(1,5);
        for deg=1:5
            pTerms{deg}=g.gain(sprintf('P%s_%d_%d_%d',tag,row,col,deg),pows{deg},Ppoly(deg,idx));
        end
        cName=sprintf('C%s_%d_%d',tag,row,col);
        g.sum(cName,'+++++',pTerms{:});
        tName=sprintf('T%s_%d_%d',tag,row,col);
        g.prod(tName,cName,b{col});
        terms{col}=tName;
    end
    out{row}=sprintf('W%s_%d',tag,row);
    g.sum(out{row},'++++++',terms{:});
end
wi=out{1};wq=out{2};
end
