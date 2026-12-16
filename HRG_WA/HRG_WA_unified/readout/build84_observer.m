function build84_observer()
% 外部独立鉴频通道。只接受辅助相位和时间戳，禁止接入主参考值、主 I/Q 或中心频率真值。
% 相位已经折回 ±π，量化为 2 µrad。跨窗与无效端点均清除该次输出的有效位。
s='WA_Common_Observer84';here=fileparts(mfilename('fullpath'));
assert(~bdIsLoaded(s));new_system(s);finishModel=onCleanup(@()close_system(s,0)); %#ok<NASGU>
set_param(s,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','20399',...
    'LoadExternalInput','off','SaveOutput','on','OutputSaveName','yout',...
    'SaveFormat','Dataset','ReturnWorkspaceOutputs','on',...
    'Description','独立共模鉴频器。端点间隔 425 帧，输入 rad，输出 mHz。步长为一帧。');
io(s,{'phase_rad','endpoint','strobe','valid'});
z=con(s,'zero','0');one=con(s,'one','1');none=con(s,'minusOne','-1');
st=cmp(s,'sample','strobe',one,'==');ok=cmp(s,'locked','valid',one,'==');
q=op(s,'roundPhase','Rounding',{gain(s,'scale','phase_rad','5e5')},'Operator','round');
x=gain(s,'radians',q,'2e-6');
mem(s,'lastPhase','0');mem(s,'lastTime','-1');mem(s,'lastOK','0');
link(s,sel(s,'phaseHold',x,st,'lastPhase'),'lastPhase',1);
link(s,sel(s,'timeHold','endpoint',st,'lastTime'),'lastTime',1);
link(s,sel(s,'okHold',sel(s,'bit',one,ok,z),st,'lastOK'),'lastOK',1);
d=sum2(s,'delta',x,'lastPhase','+-');
sn=trig(s,'sinDelta',d,'sin');cs=trig(s,'cosDelta',d,'cos');
v=op(s,'wrap','Trigonometry',{sn,cs},'Operator','atan2');
f=gain(s,'frequency',v,'1700e3/(2*pi*425)');
span=sum2(s,'age','endpoint','lastTime','+-');
pair=logic(s,'paired','AND',{ok,cmp(s,'history','lastOK',one,'=='),cmp(s,'interval',span,con(s,'N','425'),'==')});
y=holdAt(s,'df',sel(s,'ifPair',f,pair,z),st,'0');
flag=holdAt(s,'update',sel(s,'qualified',one,pair,z),st,'0');
t=holdAt(s,'t1',sel(s,'stamp','endpoint',pair,none),st,'-1');
finish(s,{'common_mHz','common_valid','common_t1'},{y,flag,t});
save_system(s,fullfile(here,[s '.slx']));
end
function y=holdAt(s,n,x,st,v)
a=[n 'Z'];mem(s,a,v);y=sel(s,n,x,st,a);link(s,y,a,1);
end

% 以下函数只在建图时运行。每次生成一个原生块，每条线均为单独标量。
function io(s,names)
for j=1:numel(names)
    add_block('built-in/Inport',[s '/' names{j}],'Port',num2str(j),'Position',[20 60*j 50 60*j+14]);
end
end
function finish(s,names,signals)
for j=1:numel(names)
    add_block('built-in/Outport',[s '/' names{j}],'Port',num2str(j),'Position',[1050 70*j 1080 70*j+14]);
    link(s,signals{j},names{j},1);
end
Simulink.BlockDiagram.arrangeSystem(s,'FullLayout','true'); set_param(s,'ZoomFactor','FitSystem');
end
function a=op(s,a,type,args,varargin)
i=numel(find_system(s,'SearchDepth',1,'Type','Block'));
x=130+floor(i/8)*118; y=55*mod(i,8)+15;
add_block(['built-in/' type],[s '/' a],'Position',[x y x+46 y+32],varargin{:});
for j=1:numel(args), link(s,args{j},a,j); end
end
function link(s,a,b,j)
line83(s,[a '/1'],[b '/' num2str(j)]);
end
function line83(s,a,b)
add_line(s,a,b,'autorouting','on');
end
function a=con(s,n,v)
a=op(s,n,'Constant',{},'Value',v,'SampleTime','1');
end
function a=sel(s,n,x,c,y)
a=op(s,n,'Switch',{x,c,y},'Criteria','u2 ~= 0');
end
function a=logic(s,n,kind,u)
a=op(s,n,'Logic',u,'Operator',kind,'Inputs',num2str(numel(u)));
end
function a=sum2(s,n,x,y,kind)
a=op(s,n,'Sum',{x,y},'Inputs',kind);
end
function a=gain(s,n,x,g)
a=op(s,n,'Gain',{x},'Gain',g);
end
function a=cmp(s,n,x,y,kind)
a=op(s,n,'RelationalOperator',{x,y},'Operator',kind);
end
function a=trig(s,n,x,kind)
a=op(s,n,'Trigonometry',{x},'Operator',kind);
end
function mem(s,n,v)
op(s,n,'UnitDelay',{},'InitialCondition',v,'SampleTime','1');
end
