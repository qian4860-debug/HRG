function report=a1_simulink_check(project)
% 真实动态Simulink台架：驱动/机械/传感节点/电荷放大/AFE五块互连，非数据回放。
% 与完整12状态频域解比较全部状态，标定辨识使用的频域记录由另一入口产生。
root=fileparts(mfilename('fullpath'));
if nargin<1
    project=root;
    while ~isfolder(fullfile(project,'HRG_WA_simulink','piezo_v10'))
        upper=fileparts(project); assert(~strcmp(project,upper),'请传入 HRG_WA 根目录'); project=upper;
    end
end
src=fullfile(project,'research','port_deembedding_20261103');
for folder={'models',fullfile('evidence','scalar82')}
    if ~isfolder(fullfile(root,folder{1})), mkdir(fullfile(root,folder{1})); end
end
addpath(fullfile(project,'HRG_WA_simulink','piezo_v10','revision_v10_2_cn'));
if ~isfolder(fullfile(root,'models')),mkdir(fullfile(root,'models'));end
if ~isfolder(fullfile(root,'evidence')),mkdir(fullfile(root,'evidence'));end
p=jsondecode(fileread(fullfile(src,'data','private_score','simulink_parameters.json')));
p.driver_tau=p.driver_tau(:);p.afe_bw=p.afe_bw(:);p.Rs=80000;
[~,~,~,A,B]=pcn_plant(p);w=2*pi*p.f0;q=p.charge_target;v=max(1e-6,w*q*p.Rs);
sc=[q q w*q w*q 1 1 v v q/p.Cf q/p.Cf q/p.Cf q/p.Cf];S=diag(sc);
An=S\A*S;Bn=S\B;
freqs=[600 998.5 1400 6500];U=zeros(2,numel(freqs));X=zeros(12,numel(freqs));
for k=1:numel(freqs)
 U(:,k)=.01*exp(1i*[.3*k;.17+.6*k]);s=2i*pi*freqs(k);
 X(:,k)=S*((s*eye(12)-An)\(Bn*U(:,k)));
end
x0=sum(real(X),2);name='hrg_wa_a1_port_deembedding';
if bdIsLoaded(name),close_system(name,0);end
load_system('simulink');new_system(name);
set_param(name,'Solver','ode113','SolverType','Variable-step','RelTol','1e-10','AbsTol','1e-12',...
 'MaxStep','1/200000','StopTime','.04','ReturnWorkspaceOutputs','on');
% 连续多正弦源避免ZOH/线性插值引入未声明的相位与混叠误差。

for j=1:2
 sumname=sprintf('Sum_%d',j);add_block('simulink/Math Operations/Sum',[name '/' sumname],...
  'Inputs','++++','Position',[175 170+270*(j-1) 195 200+270*(j-1)]);
 for k=1:numel(freqs)
  n=sprintf('Sine_%d_%d',j,k);
  add_block('simulink/Sources/Sine Wave',[name '/' n],'Amplitude',num2str(abs(U(j,k)),17),...
   'Frequency',num2str(2*pi*freqs(k),17),'Phase',num2str(angle(U(j,k))+pi/2,17),...
   'SampleTime','0','Position',[25 100+270*(j-1)+50*(k-1) 100 125+270*(j-1)+50*(k-1)]);
  add_line(name,[n '/1'],[sumname '/' num2str(k)],'autorouting','on');
 end

end
% 由 A、B 的非零系数展开为标量增益和积分器。先计算归一化导数，再恢复 SI 量纲。
labels={'Qx','Qy','Vx','Vy','DriveX','DriveY','SenseX','SenseY','AmpX','AmpY','AfeX','AfeY','Ux','Uy'};
srcs={'Head/1','Head/2','Head/3','Head/4','Driver/1','Driver/2','Sensor/1','Sensor/2',...
    'ChargeAmp/1','ChargeAmp/2','AFE/1','AFE/2','Sum_1/1','Sum_2/1'};
M=[A B];
section(name,'Driver',5:6,13:14,M,x0,sc,labels,[300 270 420 370]);
section(name,'Head',1:4,5:8,M,x0,sc,labels,[530 60 700 220]);
section(name,'Sensor',7:8,[3:6 13:14],M,x0,sc,labels,[520 330 700 550]);
section(name,'ChargeAmp',9:10,7:8,M,x0,sc,labels,[805 355 940 470]);
section(name,'AFE',11:12,9:10,M,x0,sc,labels,[1010 355 1130 470]);
connectInputs(name,'Driver',srcs,13:14); connectInputs(name,'Head',srcs,5:8);
connectInputs(name,'Sensor',srcs,[3:6 13:14]);
connectInputs(name,'ChargeAmp',srcs,7:8); connectInputs(name,'AFE',srcs,9:10);
% 每个模块内部单独记录各物理量，顶层只留闭环线及观测采样。
add_block('simulink/Discrete/Zero-Order Hold',[name '/Spectrum_Sample_40kHz'],'SampleTime','1/40000','Position',[1210 365 1290 405]);
line(name,'AFE/1','Spectrum_Sample_40kHz/1');
load_system('dspsnks4');add_block(sprintf('dspsnks4/Spectrum\nAnalyzer'),[name '/Spectrum_AFE'],...
 'OpenAtSimulationStart','off','SampleRateSource','Property','SampleRate','40000','SpectrumUnits','dBV','Position',[1380 350 1490 420]);
line(name,'Spectrum_Sample_40kHz/1','Spectrum_AFE/1');
add_block('simulink/Sinks/Scope',[name '/AfeY'],'OpenAtSimulationStart','off','Position',[1200 470 1250 520]);
line(name,'AFE/2','AfeY/1');
% 机械电荷的两条输出只用于观测，速度信号进入端口反馈。
for i=1:2
    add_block('simulink/Sinks/Scope',[name '/Trace' labels{i}],'OpenAtSimulationStart','off','Position',[800 70*i 855 70*i+45]);
    line(name,srcs{i},['Trace' labels{i} '/1']);
end
set_param(name,'ZoomFactor','FitSystem'); modelpath=fullfile(root,'models',[name '.slx']);
save_system(name,modelpath); audit=scalar_audit(name);
out=sim(name); t=out.log_Qx.Time; actual=zeros(numel(t),12);
for i=1:12
    ts=out.get(['log_' labels{i}]); assert(isequal(ts.Time,t)); actual(:,i)=ts.Data(:);
end
expected=zeros(numel(t),12);
for k=1:numel(freqs),expected=expected+real(exp(2i*pi*freqs(k)*t)*X(:,k).');end
err=(actual-expected)./sc;
report=struct('audit',audit,'states',12,'samples',numel(t),'maximum_normalized_error',max(abs(err),[],'all'),...
 'normalized_RMS_error',sqrt(mean(err.^2,'all')),'scope','连续Simulink模块互连对频域稳态解；非硬件或控制闭环');
limits=jsondecode(fileread(fullfile(src,'acceptance.json')));
assert(report.maximum_normalized_error<limits.simulink_normalized_max_error);
fid=fopen(fullfile(root,'evidence','scalar82','simulink_scoreboard.json'),'w','n','UTF-8');fprintf(fid,'%s\n',jsonencode(report));fclose(fid);
% 保存实际时域记录，便于逐点检查；不依赖.mat被忽略文件。
writematrix([t actual expected],fullfile(root,'evidence','scalar82','simulink_states.csv'));
f=figure('Visible','off','Position',[100 100 1350 750]);tiledlayout(2,3);
for k=1:6
 nexttile;plot(t,actual(:,2*k-1:2*k));title([labels{2*k-1} ' / ' labels{2*k}],'Interpreter','none');xlabel('时间 [s]');grid on;
end
sgtitle('A1 原生动态模块台架｜各电路参考面实际波形｜合成参数');
exportgraphics(f,fullfile(root,'evidence','scalar82','simulink_waveforms.png'),'Resolution',130);close(f);
print(['-s' name],'-dpng','-r100',fullfile(root,'models','a1_structure82.png'));
fprintf('A1 Simulink 12-state scoreboard: max normalized error %.6g\n',report.maximum_normalized_error);
close_system(name,0);
end

function section(m,tag,states,inputs,M,x0,sc,labels,rect)
% 差分矩阵仅用于建模时枚举非零增益。仿真时各通道独立传输和积分。
p=[m '/' tag]; add_block('built-in/Subsystem',p,'Position',rect);
for j=1:numel(inputs)
    b=labels{inputs(j)};
    add_block('built-in/Inport',[p '/' b],'Port',num2str(j),'Position',[25 65*j 55 65*j+14]);
end
y=35;
for j=1:numel(states)
    i=states(j); b=labels{i}; src=find(M(i,:)~=0);
    assert(all(ismember(src,[inputs states])));
    center=y+25*(numel(src)-1);
    total=['Sum_' b]; integral=['Integrate_' b]; si=['SI_' b];
    add_block('simulink/Math Operations/Sum',[p '/' total],'Inputs',repmat('+',1,numel(src)),...
        'Position',[570 y-18 595 max(y+20,2*center-y+18)]);
    add_block('simulink/Continuous/Integrator',[p '/' integral],'InitialCondition',num2str(x0(i)/sc(i),17),...
        'Position',[660 center-20 700 center+20]);
    add_block('simulink/Math Operations/Gain',[p '/' si],'Gain',num2str(sc(i),17),...
        'Position',[775 center-20 860 center+20]);
    add_block('built-in/Outport',[p '/' b],'Port',num2str(j),'Position',[1010 center-7 1040 center+7]);
    add_block('simulink/Sinks/To Workspace',[p '/Log' b],'VariableName',['log_' b],'SaveFormat','Timeseries',...
        'Position',[950 center+40 1050 center+72]);
    line(p,[total '/1'],[integral '/1']); line(p,[integral '/1'],[si '/1']);
    line(p,[si '/1'],[b '/1']); line(p,[si '/1'],['Log' b '/1']);
    y=y+50*numel(src)+95;
end
y=35;
for i=states
    b=labels{i}; src=find(M(i,:)~=0); col=0;
    for j=src
        col=col+1; g=[labels{j} '_to_' b]; from=labels{j};
        if ismember(j,states), from=['SI_' from]; end
        add_block('simulink/Math Operations/Gain',[p '/' g],'Gain',num2str(M(i,j)/sc(i),17),...
            'Position',[390 y-13 495 y+13]);
        line(p,[from '/1'],[g '/1']); line(p,[g '/1'],['Sum_' b '/' num2str(col)]);
        y=y+50;
    end
    y=y+95;
end
end

function connectInputs(m,tag,src,idx)
for j=1:numel(idx), line(m,src{idx(j)},[tag '/' num2str(j)]); end
end

function line(model,source,target)
add_line(model,source,target,'autorouting','on');
end

function audit=scalar_audit(m)
% 逐层审查可见端口，诊断与时序输出也必须为单个实数。
blocks=find_system(m,'LookUnderMasks','all','FollowLinks','off','Type','Block');
types=get_param(blocks,'BlockType');
assert(~any(ismember(types,{'Mux','Demux','BusCreator','BusSelector','BusAssignment','Selector','StateSpace','MATLABFcn'})));
feval(m,[],[],[],'compile');
cleanup=onCleanup(@()feval(m,[],[],[],'term')); ports=0;
for j=1:numel(blocks)
    b=blocks{j}; w=get_param(b,'CompiledPortWidths'); q=[w.Inport(:);w.Outport(:)];
    assert(all(q==1),'检测到非标量端口 %s',b); ports=ports+numel(q);
    t=get_param(b,'CompiledPortDataTypes');
    assert(~any(startsWith([t.Inport(:);t.Outport(:)],'Bus:')));
end
audit=struct('blocks',numel(blocks),'scalar_ports',ports,'non_scalar',0);
end
