function build84c_health(sys)
% 在空白子系统内建立共模健康门。常数内置，端口顺序和原因码与 health84c 相同。
% 每拍为 1 帧，所有寄存器只随 accepted 更新。计数为标量 double，尚未做 RTL 量化。
s=getfullname(sys);
inputs={'cm','cv','ct','packet','t1','count','cmd','resp'};
for j=1:numel(inputs)
    add_block('built-in/Inport',[s '/' inputs{j}],'Port',num2str(j),'Position',[20 j*52 50 j*52+14]);
end
z=c('zero',0);one=c('one',1);
sample=cmp('accepted',block('acceptBit','DataTypeConversion',{'packet'},'OutDataTypeStr','double'),one,'==');
locked=cmp('locked',block('validBit','DataTypeConversion',{'cv'},'OutDataTypeStr','double'),one,'==');
aligned=cmp('aligned','ct','t1','==');
bounded=cmp('inRange',block('magnitude','Abs',{'cm'}),c('limit',900),'<=');
ok=both('fresh',{locked,aligned,bounded});
last=state('lastEndpoint',-1);update(last,'t1');
prev=state('prevFreq',0);update(prev,'cm');
wasOK=state('prevFresh',0);update(wasOK,sel('validNumber',one,ok,z));
span=add2('spacing','t1',last,'+-');
gap=both('missing',{cmp('seen',last,z,'>='),cmp('nonadjacent',span,c('period',425),'~=')});
usable=both('compare',{ok,cmp('previousOK',wasOK,one,'=='),block('contiguous','Logic',{gap},'Operator','NOT')});
d=block('absDelta','Abs',{add2('difference','cm',prev,'+-')});
same=state('repeatZ',0);
equal=cmp('unchanged',d,c('tolerance',1e-8),'<=');
inc=cap('repeatMax',add2('successor',same,one,'++'),4);
count=sel('repeatCount',inc,both('repeat',{usable,equal}),z);update(same,count);
% 连续四次与前两包相同，检测双码重放。失步后须重新积累两包相邻历史。
prev2=state('twoBack',0);update(prev2,prev);
hadPair=state('hadPair',0);update(hadPair,sel('pairBit',one,usable,z));
same2=state('repeat2Z',0);
diff2=block('absDiff2','Abs',{add2('delta2','cm',prev2,'+-')});
match2=both('canRepeat2',{usable,cmp('history2',hadPair,one,'=='),cmp('match2',diff2,'tolerance','<=')});
count2=sel('cycleLength',cap('cycleMax',add2('cycleInc',same2,one,'++'),4),match2,z);
update(same2,count2);
oneCode=cmp('oneCode',count,c('fourIntervals',4),'>=');
twoCode=cmp('twoCode',count2,'fourIntervals','>=');
stuck=block('stuck','Logic',{oneCode,twoCode},'Operator','OR','Inputs','2');
acc=state('activityZ',0);
large=cmp('largeDelta',d,c('quietLimit',.08),'>');
step=sel('increment',c('rise',3),large,c('decay',-1));
next=cap('activityRange',add2('accumulate',acc,step,'++'),13);
activity=sel('score',next,usable,z);update(acc,activity);
noisy=cmp('noisy',activity,c('trip',10),'>=');
% 新增计数和配对激励。上电未连接用 -1、0、0 显式标识，接入后不允许静默回退。
armed=state('pilotActive',0);oldCommand=state('previousCommand',0);update(oldCommand,'cmd');
used=block('active','Logic',{cmp('lastOn',armed,one,'=='),cmp('hasCount','count',c('none',-1),'~='),...
    cmp('hasCommand','cmd',z,'~='),cmp('hasReply','resp',z,'~=')},'Operator','OR','Inputs','4');
update(armed,sel('activeAsNumber',one,used,z));
absCmd=block('absCmd','Abs',{'cmd'});
absStep=block('absStep','Abs',{add2('cmdDelta','cmd',oldCommand,'+-')});
newCmd=block('freshCommand','Logic',{gap,cmp('changed',absStep,c('minDelta',.02),'>')},'Operator','OR','Inputs','2');
pilot=both('pilot',{cmp('aboveFloor',absCmd,c('minPilot',.06),'>='),cmp('belowCap',absCmd,c('maxPilot',.20),'<='),newCmd});
error=block('absError','Abs',{add2('err',add2('readBack','resp','cm','+-'),'cmd','+-')});
response=cmp('matches',error,c('tolerancePilot',.003),'<=');
r=sel('noiseCode',c('six',6),noisy,z);
passive=sel('stuckCode',c('five',5),stuck,r);
r=sel('responseCode',r,response,c('nine',9));
r=sel('commandCode',r,pilot,c('eight',8));
r=sel('countCode',r,cmp('pulses','count','t1','=='),c('seven',7));
r=sel('mode',r,used,passive);
r=sel('gapCode',c('four',4),gap,r);
r=sel('rangeCode',r,bounded,c('three',3));
r=sel('timestampCode',r,aligned,c('two',2));
r=sel('lockCode',r,locked,one);
output('healthy',1,sel('trusted',one,both('pass',{sample,cmp('clear',r,z,'==')}),z));
output('reason',2,sel('sampleReason',r,sample,z));
Simulink.BlockDiagram.arrangeSystem(s,'FullLayout','true');set_param(s,'ZoomFactor','FitSystem');

    function name=block(name,kind,args,varargin)
        i=numel(find_system(s,'SearchDepth',1,'Type','Block'));
        x=130+floor(i/8)*120;y=65*mod(i,8)+20;
        add_block(['built-in/' kind],[s '/' name],'Position',[x y x+48 y+32],varargin{:});
        for port=1:numel(args),wire(args{port},name,port);end
    end
    function wire(a,b,port)
        add_line(s,[a '/1'],[b '/' num2str(port)],'autorouting','on');
    end
    function output(name,port,src)
        add_block('built-in/Outport',[s '/' name],'Port',num2str(port),'Position',[1350 100*port 1380 100*port+14]);
        wire(src,name,1);
    end
    function out=c(name,num)
        out=block(name,'Constant',{},'Value',num2str(num,16),'SampleTime','1');
    end
    function out=state(name,ic)
        out=block(name,'UnitDelay',{},'InitialCondition',num2str(ic),'SampleTime','1');
    end
    function update(mem,x)
        wire(sel([mem 'Hold'],x,sample,mem),mem,1);
    end
    function out=sel(name,x,test,y)
        out=block(name,'Switch',{x,test,y},'Criteria','u2 ~= 0');
    end
    function out=both(name,args)
        out=block(name,'Logic',args,'Operator','AND','Inputs',num2str(numel(args)));
    end
    function out=cmp(name,x,y,op)
        out=block(name,'RelationalOperator',{x,y},'Operator',op);
    end
    function out=add2(name,x,y,op)
        out=block(name,'Sum',{x,y},'Inputs',op);
    end
    function out=cap(name,x,mx)
        out=block(name,'Saturate',{x},'UpperLimit',num2str(mx),'LowerLimit','0');
    end
end
