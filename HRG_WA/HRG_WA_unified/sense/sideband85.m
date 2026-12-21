function sideband85(g,p,mode)
% 由独立 DAC 监视电压重建直通电流。只用电路标定系数、门信号和历史电压。
% 三种电路随槽切换，复用模式驱动窗和读出窗间的两个空窗均泄放。
% 原始与抵消后的读出电流均保留给下游同步边带检查。第4口策略编号0/1/2。
g.input({'sense_A','dacMonitor_V','read','arm','drive'});
ws=get_param(bdroot(g.s),'ModelWorkspace');f=fc85_coeffs(p,mode);
for key=fieldnames(f)',assignin(ws,key{1},f.(key{1}));end
if mode~=3
    g.op('Terminator','fixedRead',{'read'});g.op('Terminator','fixedDrive',{'drive'});
end
names={'Driver','Pos','Neg','dacMonitor_V'};
for j=1:3,g.delay(names{j},p.Ts);end
for j=1:3
    slots=1+2*(mode==3 && j>1);
    for k=1:slots
        key=sprintf('Path_%d_%d',j,k);g.sub(key,@portupdate,j,k);
        g.link(key,names{:});src{k}=key; %#ok<AGROW>
    end
    a=src{1};
    if slots==3
        r=['Read' names{j}];d=['Drive' names{j}];
        g.op('Switch',r,{src{2},'read',src{3}},'Threshold','0.5');
        g.op('Switch',d,{a,'drive',r},'Threshold','0.5');a=d;
    end
    g.wire(a,names{j});
end
if mode==3
    g.sum('Differential','+-','Pos','Neg');g.prod('Window','read','Differential');
    g.gain('Estimate','Window',.5/p.rRead);
else
    g.gain('Estimate','Neg',-1/p.rRead);
end
g.op('Gain','Trim',{'Estimate'},'Gain','fcTrim','Multiplication','Element-wise(K.*u)');
g.sum('Rejected','+-','sense_A','Trim');
g.op('Switch','Select',{'Rejected','arm','sense_A'},'Threshold','1.5');
g.output({'corrected_A','replica_A'},{'Select','Trim'});
end

function portupdate(g,j,k)
names={'u','vp','vn','monitor'};g.input(names);
for i=1:4
    x{i}=['Tap_' names{i}]; %#ok<AGROW>
    g.op('Gain',x{i},names(i),'Gain',sprintf('fc%d%d%d',k,j+2,i+2),'Multiplication','Element-wise(K.*u)');
end
g.sum('Add','++++',x{:});g.output({'next'},{'Add'});
end
