function build84_receiver(sys)
% 在空白原生子系统内建立第84号接收器。输入序号从1开始，端点与本地帧号从0开始。
% 工作区常量 origin、minSplit、maxSplit，频差单位 mHz。每条输入、输出都是独立 double 标量。
% 顺序与第83号原生图保持一致，第三口 event 为合法报头被消费，含载荷无效的情况。
ports(sys,{'df','valid','strobe','seq','t0','t1','status'});
node(sys,'Clock425',@clock425,{});
node(sys,'Header',@header,{'Clock425/2','Clock425/3','Clock425/4','seq','t0','t1','strobe','status'});
node(sys,'Payload',@payload,{'df','valid','Header/1'});
node(sys,'Lease',@lease,{'df','t1','Clock425/1','Header/3','Payload/1','Payload/2'});
node(sys,'Reason',@reason,{'Header/3','Header/2','Header/1','Payload/1','Lease/2','Lease/4'});
block(sys,'eventD','DataTypeConversion',{'Header/1'},'OutDataTypeStr','double');
block(sys,'acceptedD','DataTypeConversion',{'Payload/1'},'OutDataTypeStr','double');
finish(sys,{'value','live','event','age','accepted','reason','tick'},...
    {'Lease/1','Lease/2','eventD','Lease/3','acceptedD','Reason/1','Clock425/1'});
end

function clock425(s)
% 自由运行的同域时基。当前拍先更新右端点和16位回卷序号，再由 Header 做同拍比较。
ports(s,{});
z=kon(s,'zero','0'); one=kon(s,'one','1'); n=kon(s,'width','425');
reg(s,'tickZ','0'); reg(s,'endZ','origin'); reg(s,'seqZ','0'); reg(s,'startedZ','0');
link(s,add(s,'tickPlus','tickZ',one,'++'),'tickZ',1);
next=add(s,'nextEnd','endZ',n,'++');
edge=cmp(s,'atEnd','tickZ',next,'==');
right=pick(s,'rightNow','tickZ',edge,'endZ'); link(s,right,'endZ',1);
wrap=cmp(s,'roll','seqZ',kon(s,'last16','65535'),'==');
nq=pick(s,'inc16',z,wrap,add(s,'seqPlus','seqZ',one,'++'));
q=pick(s,'indexNow',nq,edge,'seqZ'); link(s,q,'seqZ',1);
started=pick(s,'started',one,edge,'startedZ'); link(s,started,'startedZ',1);
ok=gate(s,'inWindow','AND',{cmp(s,'full',started,one,'=='),...
    cmp(s,'timely',add(s,'lag','tickZ',right,'+-'),kon(s,'delayMax','20'),'<=')});
finish(s,{'tick','right','index','open'},{'tickZ',right,q,ok});
end

function header(s)
% seen 在合法报头到达时推进，避免同一时戳先发无效包、再发伪重试。状态不佳时不消费。
ports(s,{'right','index','open','seq','t0','t1','strobe','status'});
one=kon(s,'one','1');reg(s,'seen','-1');
online=cmp(s,'onLine','status',one,'=='); pulse=cmp(s,'hasPacket','strobe',one,'==');
left=add(s,'left','right',kon(s,'width','425'),'+-');
match=gate(s,'aligned','AND',{cmp(s,'seqOK','seq','index','=='),...
    cmp(s,'startOK','t0',left,'=='),cmp(s,'endOK','t1','right','==')});
valid=gate(s,'consume','AND',{online,pulse,'open',match,cmp(s,'newer','right','seen','>')});
link(s,pick(s,'nextSeen','right',valid,'seen'),'seen',1);
finish(s,{'event','packet','connected'},{valid,pulse,online});
end

function payload(s)
% 静态物理范围独立于后续偏置、灵敏度的标定适用域。
ports(s,{'df','valid','event'});
ok=gate(s,'inRange','AND',{cmp(s,'goodBit','valid',kon(s,'one','1'),'=='),...
    cmp(s,'lower','df',kon(s,'minDf','minSplit'),'>='),...
    cmp(s,'upper','df',kon(s,'maxDf','maxSplit'),'<=')});
accept=gate(s,'store','AND',{'event',ok});
invalid=gate(s,'revoke','AND',{'event',gate(s,'bad','NOT',{ok})});
finish(s,{'accepted','invalid'},{accept,invalid});
end

function lease(s)
% 报文生存期从物理右端点开始。先算旧租约是否刚刚到期，再处理新接收，避免多打一拍。
ports(s,{'df','t1','tick','connected','accepted','invalid'});
zero=kon(s,'zero','0');one=kon(s,'one','1');reg(s,'stampZ','-1');reg(s,'cacheZ','50');reg(s,'liveZ','0');
stamp=pick(s,'stamp','t1','accepted','stampZ');link(s,stamp,'stampZ',1);
stored=pick(s,'store','df','accepted','cacheZ');link(s,stored,'cacheZ',1);
elapsed=add(s,'sinceStamp','tick','stampZ','+-');
was=cmp(s,'wasLive','liveZ',one,'==');
expired=gate(s,'ended','AND',{was,cmp(s,'limit',elapsed,kon(s,'expiry','445'),'>=')});
retain=gate(s,'retain','AND',{was,'connected',gate(s,'stillGood','NOT',{'invalid'}),...
    gate(s,'unexpired','NOT',{expired})});
live=gate(s,'active','OR',{'accepted',retain});
d=pick(s,'liveD',one,live,zero);link(s,d,'liveZ',1);
safe=pick(s,'safe',stored,live,kon(s,'blank','50'));
age=pick(s,'elapsed',add(s,'atSample','tick',stamp,'+-'),...
    cmp(s,'hasStamp',stamp,zero,'>='),kon(s,'unseen','-1'));
finish(s,{'value','live','age','expired'},{safe,d,age,expired});
end

function reason(s)
% 单拍状态码优先级为离线、收到报文、有效租约刚过期、保持或空闲。
ports(s,{'connected','packet','event','accepted','live','expired'});
for k=0:6,key{k+1}=kon(s,['code' num2str(k)],num2str(k));end %#ok<AGROW>
idle=pick(s,'onIdle',key{2},'live',key{1});
idle=pick(s,'timeout',key{6},'expired',idle);
status=pick(s,'payloadStatus',key{3},'accepted',key{4});
status=pick(s,'headerStatus',status,'event',key{5});
status=pick(s,'arrival',status,'packet',idle);
finish(s,{'code'},{pick(s,'lineStatus',status,'connected',key{7})});
end

% 建图助手只调用内置原生块。列表用于布线，在线没有向量或复合信号。
function node(s,n,build,u)
p=[s '/' n];add_block('built-in/Subsystem',p,'Position',[230 45 420 275]);
build(p);
for k=1:numel(u),link(s,u{k},n,k);end
end
function ports(s,names)
for k=1:numel(names)
    add_block('built-in/Inport',[s '/' names{k}],'Port',num2str(k),'Position',[15 55*k 45 55*k+14]);
end
end
function finish(s,names,u)
for k=1:numel(names)
    add_block('built-in/Outport',[s '/' names{k}],'Port',num2str(k),'Position',[950 60*k 980 60*k+14]);
    link(s,u{k},names{k},1);
end
Simulink.BlockDiagram.arrangeSystem(s,'FullLayout','true');set_param(s,'ZoomFactor','FitSystem');
end
function link(s,x,n,j)
if ~contains(x,'/'),x=[x '/1'];end
add_line(s,x,[n '/' num2str(j)],'autorouting','on');
end
function n=block(s,n,type,u,varargin)
k=numel(find_system(s,'SearchDepth',1,'Type','Block'));
x=100+120*floor(k/7);y=25+mod(k,7)*70;
add_block(['built-in/' type],[s '/' n],'Position',[x y x+45 y+34],varargin{:});
for i=1:numel(u),link(s,u{i},n,i);end
end
function x=kon(s,n,value)
x=block(s,n,'Constant',{},'Value',value,'SampleTime','1');
end
function reg(s,n,value)
block(s,n,'UnitDelay',{},'InitialCondition',value,'SampleTime','1');
end
function x=cmp(s,n,a,b,c)
x=block(s,n,'RelationalOperator',{a,b},'Operator',c);
end
function x=add(s,n,a,b,signs)
x=block(s,n,'Sum',{a,b},'Inputs',signs);
end
function x=gate(s,n,op,u)
x=block(s,n,'Logic',u,'Operator',op,'Inputs',num2str(numel(u)));
end
function x=pick(s,n,a,c,b)
x=block(s,n,'Switch',{a,c,b},'Criteria','u2 ~= 0');
end
