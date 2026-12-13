function report=check_wa_carrier(p)
% 验证载波标量实现。先遍历编译端口，再以同步四阶 Runge-Kutta 和矩阵指数独立比对。
% 矩阵仅用于解析解和离线评分，不进入模型。速度除以标称角频率后与位移同尺度。
root=fileparts(fileparts(mfilename('fullpath')));
addpath(root); if nargin<1, p=wa_parameters(); end
m='hrg_wa_carrier';
assert(~bdIsLoaded(m),'请先关闭载波模型');
load_system(fullfile(root,[m '.slx'])); done=onCleanup(@()close_system(m,0));
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
ban={'BusCreator','BusSelector','BusAssignment','BusToVector','Mux','Demux',...
    'S-Function','MATLABFcn','MATLABSystem','InterpretedMATLABFcn','FromWorkspace',...
    'Selector','Concatenate','Goto','From','Reshape','StateSpace'};
assert(~any(ismember(get_param(blocks,'BlockType'),ban)));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));
feval(m,[],[],[],'compile'); term=onCleanup(@()feval(m,[],[],[],'term'));
ports=0;
for i=1:numel(blocks)
    w=get_param(blocks{i},'CompiledPortWidths');
    widths=[w.Inport(:);w.Outport(:)]; assert(all(widths==1));
    dt=get_param(blocks{i},'CompiledPortDataTypes');
    assert(~any(startsWith([dt.Inport(:);dt.Outport(:)],'Bus:')));
    ports=ports+numel(widths);
end
clear term
report=struct('release',version('-release'),'blocks',numel(blocks),'scalar_ports',ports,...
    'forbidden_blocks',0,'samples',0,'RK4_limit',1e-9,'expm_limit',3e-4);
for j=1:3
    c=p; c.duration=.02; fx=0; fy=0; acc=0;
    if j==2
        c.omega=-4.3; c.dgamma=.001; c.splitHz=.12;
        c.temperature=52; c.detuningHz=3; c.initialTheta=.38;
        c.initialQuadRatio=-.08; fx=4e6; fy=-9e5; acc=250;
    elseif j==3
        c.omega=0; c.initialTheta=-.2; c.dgamma=0; c.splitHz=0;
        c.initialQuadRatio=0; acc=-90; c.temperature=-15;
    end
    r=sim(wa_carrier_input(c,acc,fx,fy));
    t=r.yout.getElement(1).Values.Time;
    assert(abs(t(end)-c.duration)<1e-12);
    labels={'x','y','vx','vy'};
    vals=zeros(numel(t),4);
    for i=1:4
        sig=r.yout.getElement(i);
        assert(endsWith(sig.BlockPath.getBlock(1),['/' labels{i}]) && isequal(sig.Values.Time,t));
        vals(:,i)=sig.Values.Data(:);
    end
    % 从初始椭圆独立推导位移与速度，不抄模型初始值。
    w0=2*pi*c.f0; a=sqrt(c.initialEnergy/(1+c.initialQuadRatio^2));
    b=c.initialQuadRatio*a;
    x=a*cos(2*c.initialTheta); y=a*sin(2*c.initialTheta);
    vx=w0*b*sin(2*c.initialTheta); vy=-w0*b*cos(2*c.initialTheta);
    z0=[x;y;vx;vy;1]; h=c.fullStep; scale=[1,1,1/w0,1/w0]; err=0;
    for i=1:numel(t)
        err=max(err,max(abs((vals(i,:)-[x,y,vx,vy]).*scale)));
        if i==numel(t), break; end
        [a1,b1,c1,d1]=wa_full_rhs(x,y,vx,vy,c.omega,acc,c.temperature,fx,fy,c);
        [a2,b2,c2,d2]=wa_full_rhs(x+h*a1/2,y+h*b1/2,vx+h*c1/2,vy+h*d1/2,c.omega,acc,c.temperature,fx,fy,c);
        [a3,b3,c3,d3]=wa_full_rhs(x+h*a2/2,y+h*b2/2,vx+h*c2/2,vy+h*d2/2,c.omega,acc,c.temperature,fx,fy,c);
        [a4,b4,c4,d4]=wa_full_rhs(x+h*a3,y+h*b3,vx+h*c3,vy+h*d3,c.omega,acc,c.temperature,fx,fy,c);
        x=x+h*(a1+2*a2+2*a3+a4)/6; y=y+h*(b1+2*b2+2*b3+b4)/6;
        vx=vx+h*(c1+2*c2+2*c3+c4)/6; vy=vy+h*(d1+2*d2+2*d3+d4)/6;
    end
    J=[0 -1;1 0]; T=@(a)[cos(4*a) sin(4*a);sin(4*a) -cos(4*a)];
    w=2*pi*(c.f0+c.detuningHz+c.f0*c.temperatureCoeff*(c.temperature-c.referenceTemperature));
    K=w*w*eye(2)-w*2*pi*c.splitHz*T(c.stiffnessAxis)+2*c.bryan*acc*J;
    D=2*c.gamma*eye(2)+c.dgamma*T(c.dampingAxis)+4*c.bryan*c.omega*J;
    A=[zeros(2) eye(2) zeros(2,1);-K -D [fx;fy];zeros(1,5)];
    z=expm(A*t(end))*z0;
    exact=norm((vals(end,:)-z(1:4)').*scale)/norm(z(1:4)'.*scale);
    fprintf('case %d n=%d RK4=%.4g expm=%.4g\n',j,numel(t),err,exact);
    assert(err<report.RK4_limit && exact<report.expm_limit);
    report.cases(j)=struct('omega',c.omega,'acc',acc,'temperature',c.temperature,'fx',fx,'fy',fy,...
        'samples',numel(t),'max_RK4_error',err,'end_expm_rel_error',exact);
    report.samples=report.samples+numel(t);
end
f=fopen(fullfile(root,'tests','check_wa_carrier.json'),'w','n','UTF-8'); assert(f>=0);
closeFile=onCleanup(@()fclose(f));
fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
