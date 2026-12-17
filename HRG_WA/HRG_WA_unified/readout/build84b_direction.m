function build84b_direction(sys)
% 第84号方向发布第二阶段。七个独立标量输入，单位 mrad/s，离散仿真每步一帧。
% 基于第84号边沿消隐，使用有符号净票和窗口均速确认。失效或消隐时不发布。
inputs={'direction','full','calibrated','event','class','rate80','rate480'};
for j=1:numel(inputs)
    add_block('built-in/Inport',[sys '/' inputs{j}],'Port',num2str(j),'Position',[20 j*60 50 j*60+14]);
end
z=const('zero',0);one=const('one',1);
hit=gate('physical','AND',{'event',cmp('positive','class',one,'==')});
op('left','UnitDelay',{},'InitialCondition','0');
remain=choose('timer',const('frames',425),hit,'left');
step=op('limit','Saturate',{add('decrement',{remain,one},'+-')},'LowerLimit','0','UpperLimit','425');
wire(step,'left',1);
blank=cmp('muted',remain,z,'>');
allow=gate('eligible','AND',{'full','calibrated',cmp('unmuted',remain,z,'==')});
candidate=choose('pick','direction',allow,z);
% 最近 425 帧净同向数至少为两个 80 ms 窗，最近 204 帧均速须同向且超过 2 µrad/s。
votes=rolling('votes',candidate,425);
fast=rolling('shortRate','rate80',204);
enough=cmp('quorum',mul('signedCount',candidate,votes),const('required',272),'>=');
above=cmp('nonStationary',mul('signedRate',candidate,fast),const('minimum',204*.002),'>');
aligned=cmp('slowAgrees',mul('slowProjection',candidate,'rate480'),z,'>');
% 方向资格连续两拍同号才生效，无效时立即释放。
good=gate('qualified','AND',{enough,above,aligned});
current=choose('signNow',candidate,good,z);
prior=op('priorSign','UnitDelay',{current},'InitialCondition','0');
valid=gate('confirmed','AND',{good,cmp('consecutive',current,prior,'==')});
pub=choose('release',candidate,valid,z);
outputs={'dirValid','published','blank'};sources={valid,pub,blank};
for j=1:3
    add_block('built-in/Outport',[sys '/' outputs{j}],'Port',num2str(j),'Position',[1500 j*80 1530 j*80+14]);
    wire(sources{j},outputs{j},1);
end
Simulink.BlockDiagram.arrangeSystem(sys,'FullLayout','true');set_param(sys,'ZoomFactor','FitSystem');
    function wire(a,b,ix)
        add_line(sys,[a '/1'],sprintf('%s/%d',b,ix),'autorouting','on');
    end
    function nm=op(nm,kind,args,varargin)
        ii=numel(find_system(sys,'SearchDepth',1,'Type','Block'));
        x=110+floor(ii/8)*115;y=mod(ii,8)*64+16;
        add_block(['built-in/' kind],[sys '/' nm],'Position',[x y x+48 y+36],varargin{:});
        for kk=1:numel(args),wire(args{kk},nm,kk);end
    end
    function nm=const(name,val)
        nm=op(name,'Constant',{},'Value',num2str(val,17),'SampleTime','1');
    end
    function nm=add(name,args,signs)
        nm=op(name,'Sum',args,'Inputs',signs);
    end
    function nm=gate(name,kind,args)
        nm=op(name,'Logic',args,'Operator',kind,'Inputs',num2str(numel(args)));
    end
    function nm=cmp(name,a,b,kind)
        nm=op(name,'RelationalOperator',{a,b},'Operator',kind);
    end
    function nm=choose(name,a,c,b)
        nm=op(name,'Switch',{a,c,b},'Criteria','u2 ~= 0');
    end
    function nm=mul(name,a,b)
        nm=op(name,'Product',{a,b},'Inputs','**');
    end
    function nm=rolling(name,x0,N)
        % 保持最近 N 个标量之和，延迟和递推状态均从零开始。
        old=op([name '_tap'],'Delay',{x0},'DelayLength',num2str(N),'InitialCondition','0');
        acc=op([name '_register'],'UnitDelay',{},'InitialCondition','0');
        nm=add(name,{acc,x0,old},'++-');wire(nm,acc,1);
    end
end
