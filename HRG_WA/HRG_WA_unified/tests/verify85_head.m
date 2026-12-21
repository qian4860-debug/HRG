function report=verify85_head(project,dest)
% 第85号载波头的三方校核。激励每拍给定，输出与解析参考都在本拍更新前取样。
% ① 独立组装全耦合十态系统，对每个温度、转速、频差和槽位重新作联合矩阵指数。
% ② MATLAB 分轴小扰动传播。③ 新生成的原生标量子系统。比较双轴电流及四个机械量。
% 该测试仅检验表头离散化与门时序。闭环起振、驱检抑制及导航性能必须另行测量。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,dest=fullfile(root,'tests','head85.json');end
prior=path;paths=onCleanup(@()path(prior)); %#ok<NASGU>
u=fullfile(project,'HRG_WA_unified');
addpath(fullfile(u,'Heading'),fullfile(u,'Parameter'),fullfile(root,'Heading'));
p=piezoHeadPara();p.driveGain=40;p.dampingHalfDiff=.01;
p.betaDeg=26.4;p.E0=1;p.cc=0;p.dfHz=.075;
report=struct('release',version('-release'),'frequency_Hz',p.fs,'p',p,...
    'comparison','Per-tick MATLAB and scalar SLX versus independent 10-state ZOH, continuous, separate and shared');
load_system('simulink');
for mode=1:3
    m=['Verify_KCL85_' num2str(mode)];
    assert(~bdIsLoaded(m));new_system(m);cleanup=onCleanup(@()close_system(m,0));
    set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),'EnableMultiTasking','off',...
        'SaveFormat','Dataset','SaveOutput','on','OutputSaveName','yout','ReturnWorkspaceOutputs','on');
    g=plant83Graph(m);plant85_head(g,p,mode);g.finish();
    % 每个原生头由 Cc=0 的模型开始，随后仅用模型工作区标量改变互电容、能量和初角。
    for k=1:3
        sample=p;sample.cc=(k-1)*1e-12;
        if k==2,sample.E0=1e-6;sample.betaDeg=-16.375;end
        result=run(m,sample,mode,k);
        report.checks(3*(mode-1)+k)=result;
        fprintf('mode %d Cc=%g pF, numeric %.3g, motion %.3g, pickoff %.3g A\n',...
            mode,k-1,result.scalarError,result.motionError,result.pickoffError_A);
    end
    clear cleanup
end
assert(max([report.checks.scalarError])<1e-8);
assert(max([report.checks.motionError])<1e-6);
assert(max([report.checks.pickoffError_A])<2e-11);
report.frames=sum([report.checks.frames]);
report.ticks=sum([report.checks.ticks]);
if ~isempty(dest)
    f=fopen(dest,'w','n','UTF-8');assert(f>=0);guard=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end

function result=run(m,p,mode,k)
% 每帧改变一次温度、频差与进动方向，拍间改变电压和热噪声。
temperature=[25 25 25.5 25 24.5 25 25 25];
if k==3,temperature=[25 10 0 -40 60 85 30 25];end
speed=[0 1e-5 -1e-5 0 .1 -.15 .25 .02];
split=[0 .05 .03 .06 .054 .050 .01 .05];
frames=numel(speed);N=p.frame*frames;tick=(0:N-1)';phase=mod(tick,p.frame);
t=tick*p.Ts;frame=floor(tick/p.frame)+1;
if mode==1
    drive=true(N,1);sense=drive;bleed=false(N,1);
else
    drive=phase<800;sense=phase>=1200 & phase<2800;bleed=phase>=800 & phase<1200;
    % 偶数帧末端也泄放，奇数帧末端悬空。检验两种接法以及四种槽核。
    bleed=bleed | (phase>=2800 & mod(frame,2)==0);
end
rs=RandStream('mt19937ar','Seed',850300+mode);
ux=drive.*(.17*sin(2*pi*p.f0*t)+.002*randn(rs,N,1));
uy=drive.*(-.13*cos(2*pi*p.f0*t)+.001*randn(rs,N,1));
nx=.014*randn(rs,N,1);ny=.014*randn(rs,N,1);
values={ux,uy,speed(frame)',split(frame)',temperature(frame)',double(drive),double(sense),double(bleed),nx,ny};
ds=Simulink.SimulationData.Dataset;
for j=1:numel(values)
    s=timeseries(values{j}(:),t);s=setinterpmethod(s,'zoh');ds=ds.addElement(s);
end
[f,K]=plant85_coeffs(p,mode);in=Simulink.SimulationInput(m);
in=in.setExternalInput(ds);in=in.setModelParameter('StopTime',num2str(t(end),17));
names=fieldnames(f);
for j=1:numel(names),key=names{j};in=in.setVariable(key,f.(key),'Workspace',m);end
out=sim(in);native=zeros(N,6);
for j=1:6
    v=out.yout{j}.Values;assert(numel(v.Time)==N && max(abs(v.Time(:)-t))<1e-12);
    native(:,j)=double(v.Data(:));
end
x=[f.h85x0;zeros(4,1)];y=[f.h85y0;zeros(4,1)];
z=[sqrt(p.E0)*[cosd(2*p.betaDeg);sind(2*p.betaDeg)];zeros(8,1)];
full=zeros(N,6);approx=zeros(N,6);
for h=1:frames
    [D,C]=oracle(p,mode,speed(h),split(h),temperature(h));
    for j=(h-1)*p.frame+(1:p.frame)
        if drive(j),a=1;elseif sense(j),a=2;elseif bleed(j),a=3;else,a=4;end
        [xx,yy,ix,iy]=head85_step(x,y,ux(j),uy(j),speed(h),split(h),temperature(h),...
            drive(j),sense(j),bleed(j),nx(j),ny(j),p,mode,K);
        approx(j,:)=[ix iy x(1) y(1) x(2) y(2)];
        current=C(:,:,a)*z(7:10);
        full(j,:)=[current' z(1:4)'];
        z=D(:,:,a)*[z;ux(j);uy(j);nx(j);ny(j)];x=xx;y=yy;
    end
end
assert(all(isfinite(native),'all') && all(isfinite(full),'all'));
delta=abs(full-native);
result=struct('mode',mode,'cc_pF',p.cc*1e12,'initialEnergy',p.E0,'initialAngle_deg',p.betaDeg,...
    'temp_C',temperature,'rate_rad_s',speed,'split_Hz',split,'frames',frames,'ticks',N,...
    'scalarError',max(abs(native-approx),[],'all'),'motionError',max(delta(:,3:end),[],'all'),...
    'pickoffError_A',max(delta(:,1:2),[],'all'),'peakPickoff_A',max(abs(full(:,1:2)),[],'all'));
end

function [D,C]=oracle(p,mode,omega,split,temperature)
% 全耦合十态参考。状态按两轴位移、速度、驱动级、正组、负组排列。
% 端电压以 w*q0*Rread 为归一化，独立构造 H、C 及全部正负端接导纳。
% 矩阵指数只在离线校核中使用，绝不向原生模型注入这些值。
w=2*pi*p.f0;W=w*(1+p.tempSlope*(temperature-25))+2*pi*p.dfHz;
K=rotation(p.modalAxis)*diag(([W-pi*split W+pi*split].^2)/w)*rotation(p.modalAxis)';
B=rotation(p.dampingAxis)*diag(w/p.Q+[2 -2]*p.dampingHalfDiff)*rotation(p.dampingAxis)';
B=B+4*p.B*omega*[0 -1;1 0];
H=[eye(2);-eye(2)];cap=p.cp*eye(4)+p.cc*(H*H');vs=w*p.q0*p.rRead;
D=zeros(10,14,4);C=zeros(2,4,4);
for slot=1:4
    if mode~=3
        gd=diag([1 1 0 0])/p.rOn;gr=diag([0 0 1 1])/p.rRead;gb=zeros(4);scale=1;
    else
        gd=(slot==1)*eye(4)/p.rOn;gr=(slot==2)*eye(4)/p.rRead;
        gb=(slot==3)*eye(4)*(p.cp/p.tauBleed-p.g0);scale=.5;
    end
    A=zeros(14);A(1:2,3:4)=w*eye(2);
    A(3:4,1:4)=[-K -B];A(3:4,7:10)=p.b*p.rRead*H';A(3:4,13:14)=eye(2);
    A(5:6,[5 6 11 12])=[-eye(2) eye(2)]/p.tauDrive;
    A(7:10,3:10)=cap\[-H/p.rRead gd*H*p.driveGain/vs -(gd+gr+gb+p.g0*eye(4))];
    Z=expm(p.Ts*A);D(:,:,slot)=Z(1:10,:);C(:,:,slot)=scale*vs*H'*gr;
end
end

function R=rotation(angle)
R=[cos(angle) -sin(angle);sin(angle) cos(angle)];
end
