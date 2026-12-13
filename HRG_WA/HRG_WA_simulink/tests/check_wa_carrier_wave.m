function r=check_wa_carrier_wave()
% 用不同的时间网格单独提供五路曲线。每个求解子步用 MATLAB 标量导数独立比对。
root=fileparts(fileparts(mfilename('fullpath')));addpath(root);
p=wa_parameters();p.duration=5000*p.fullStep;p.initialTheta=.38;p.splitHz=.13;
% 速度与加速度取同一仿射转台轨迹。温度斜坡和两路外力用于压力测试，非实测。
t=p.duration; a=14/t;
omega=[0 -7;.31*t -7+.31*t*a;t 7];acc=[0 a;t a];
temp=[0 -20;.28*t 45;.55*t 38;t 17];
fx=[0 1e6;.15*t -3e6;.75*t 5e6;t 4e5];
fy=[0 -5e5;.25*t 0;.35*t -9e5;.56*t 4e6;t 0];
file=build_wa_carrier([],p,omega,acc,temp,fx,fy);
m='hrg_wa_carrier_wave';load_system(file);done=onCleanup(@()close_system(m,0));
r=ports(m);o=sim(m);sig=o.yout;times=sig.getElement(1).Values.Time;
assert(numel(times)==5001 && abs(times(end)-t)<1e-12);
v=zeros(numel(times),4);
for k=1:4
    ch=sig.getElement(k).Values;assert(isequal(ch.Time,times));
    v(:,k)=ch.Data(:);
end
% 状态向量只在离线积分器中运算。每一通道均有独立插值器。
w0=2*pi*p.f0;u=sqrt(p.initialEnergy/(1+p.initialQuadRatio^2));
z=[u*cos(2*p.initialTheta) u*sin(2*p.initialTheta) ...
    w0*u*p.initialQuadRatio*sin(2*p.initialTheta) -w0*u*p.initialQuadRatio*cos(2*p.initialTheta)];
itp=@(x)griddedInterpolant(x(:,1),x(:,2),'linear','nearest');
O=itp(omega);A=itp(acc);T=itp(temp);X=itp(fx);Y=itp(fy);
h=p.fullStep;delta=zeros(1,4);
for k=1:numel(times)
    delta=max(delta,abs(v(k,:)-z));if k==numel(times),break;end
    s=times(k);k1=rhs(s,z);k2=rhs(s+h/2,z+h*k1/2);
    k3=rhs(s+h/2,z+h*k2/2);k4=rhs(s+h,z+h*k3);
    z=z+h*(k1+2*k2+2*k3+k4)/6;
end
r.samples=numel(times);r.RK4_limit=1e-9;
r.max_RK4_error=max(delta.*[1 1 1/w0 1/w0]);
r.passed=all(isfinite(v(:))) && all(isfinite(z)) && r.max_RK4_error<r.RK4_limit;
disp(r);assert(r.passed);
f=fopen(fullfile(root,'tests','check_wa_carrier_wave.json'),'w','n','UTF-8');
assert(f>=0);c=onCleanup(@()fclose(f));fprintf(f,'%s\n',jsonencode(r,'PrettyPrint',true));
    function dz=rhs(s,z)
        [dx,dy,dvx,dvy]=wa_full_rhs(z(1),z(2),z(3),z(4),O(s),A(s),T(s),X(s),Y(s),p);
        dz=[dx dy dvx dvy];
    end
end

function r=ports(m)
% 编译检查包含温度换算及各独立查表块，禁止打包或隐式跨页信号。
blocks=find_system(m,'FollowLinks','on','LookUnderMasks','all','Type','Block');
ban={'BusCreator','BusSelector','BusAssignment','BusToVector','Mux','Demux','Selector',...
    'Concatenate','Reshape','FromWorkspace','Goto','From','S-Function','M-S-Function','MATLABFcn'};
assert(~any(ismember(get_param(blocks,'BlockType'),ban)));
feval(m,[],[],[],'compile');term=onCleanup(@()feval(m,[],[],[],'term'));
n=0;
for k=1:numel(blocks)
    w=get_param(blocks{k},'CompiledPortWidths');widths=[w.Inport(:);w.Outport(:)];
    assert(all(widths==1));n=n+numel(widths);
    p=get_param(blocks{k},'PortHandles');
    for h=[p.Inport(:);p.Outport(:)]'
        assert(strcmp(get_param(h,'CompiledBusType'),'NOT_BUS'));
    end
end
r=struct('release',version('-release'),'model',m,'blocks',numel(blocks),'scalar_ports',n,'forbidden_blocks',0);
end
