function report=verify84b_health(project,cache83,cache84,cachex,dest)
% 第84号第二阶段。独立共模健康判据回放，原生块逐帧匹配。无真值、事件时间参与在线判定。
here=fileparts(mfilename('fullpath'));root=fileparts(here);
if nargin<1||isempty(project),project=fileparts(root);end
if nargin<2||isempty(cache83),cache83=fullfile(tempdir,'WA83_pairs');end
if nargin<3||isempty(cache84),cache84=fullfile(tempdir,'WA84_blind');end
if nargin<4||isempty(cachex),cachex=fullfile(tempdir,'WA84_extra');end
if nargin<5,dest=here;end
prior=path;finishPath=onCleanup(@()path(prior)); %#ok<NASGU>
u=fullfile(project,'HRG_WA_unified');
addpath(fullfile(u,'fixtures'),fullfile(u,'readout'),fullfile(root,'readout'));
report=struct('release',version('-release'),'parameterUnits','mHz, frame, rad',...
    'period',425,'maximumAbs',900,'repeatTolerance',1e-8,'identicalReadings',5,'periodTwoReadings',6,...
    'deltaThreshold',.08,'rise',3,'decay',1,'trip',10,'ceiling',13,...
    'reasonCodes',{{'unlocked','timestamp','range','gap','stuck','activity'}});
% 各延迟复用接收测量，不能视为独立重复。额外试验沿用原行种子。
runs=0;packets=0;rejected=0;replay={};
for delay=[0 20]
    for sg=[-1 1]
        s=add84_common(case83_common(project,cache83,sg,delay));
        [n,b]=normal(s);runs=runs+1;packets=packets+n;rejected=rejected+b;
        if delay==0,replay{end+1}=s;end %#ok<AGROW>
    end
    for group=1:2
        cache=cache84;if group==2,cache=cachex;end
        for row=1:12
            seed=840731;if group==2,seed=884000+100*row+61;end
            for kind={'clean','pulse','phase','common'}
                s=add84_common(case84_blind(project,cache,row,kind{1},delay),struct('seed',seed));
                [n,b]=normal(s);runs=runs+1;packets=packets+n;rejected=rejected+b;
                if row==1 && delay==20 && strcmp(kind{1},'common'),replay{end+1}=s;end %#ok<AGROW>
            end
        end
    end
end
report.normal=struct('runs',runs,'packets',packets,'falseTrips',rejected,...
    'note','Historical common signs, blind and extra tracks at delay 0 and 20. Delay clones share innovations.');
assert(runs==196 && rejected==0);
s=case84_blind(project,cache84,1,'clean',0);
base=add84_common(s);ix=find(base.refStrobe);num=numel(ix);
% 一段有明确开始和恢复的卡死。计时按报文计数，非采样帧不计入拒绝。
frozen=base;frozen.common_mHz(ix(9:24))=frozen.common_mHz(ix(9));
[h,r]=check(frozen);assert(isequal(find(r(ix)==5),(13:24)') && h(ix(25))==1);
report.freeze=exposure(h(ix),9,24);
% 显式硬故障、越界、漏包、短时量化重复及真实共模跨幅。硬故障不借用旧的历史。
hard=base;hard.commonValid(ix(3))=0;hard.commonT1(ix(6))=hard.refT1(ix(6))-425;
hard.common_mHz(ix(8))=901;hard.refStrobe(ix(11))=0;
hard.common_mHz(ix(14:17))=200;hard.common_mHz(ix(18:20))=[200.75;199.25;200];
[h,r]=check(hard);assert(isequal(r(ix([3 6 8 12])),(1:4)') && ~h(ix(11)) && all(h(ix(14:20))));
report.gaps=struct('missingPacket',11,'rejectedPacket',12,'restoredPacket',13,...
    'reasons',r(ix(1:20))');assert(h(ix(13))==1);
% 零噪声且恰好为量化步长整数倍时，恒定读数与卡死完全同观测。
quiet=base;quiet.common_mHz(ix)=200;[h,r]=check(quiet);assert(all(r(ix(5:end))==5));
report.constantCounterexample=struct('constant_mHz',200,'falseTrips',nnz(~h(ix)),'packets',num);
% 经物理偏频、端点高斯噪声、折相及 2 µrad 量化全链路构造低噪声反例。
% 一窗频率取整格时，跨 ±pi 前后可能改变一格。正常测量仍会连续重复五包。
quantum=2e-6*1700e3/(2*pi*425);fc=round(200/quantum)*quantum;
lowInput=s;lowInput.df0True_mHz(:)=fc;
low=add84_common(lowInput,struct('sigma_rad',.05e-6,'seed',840731));
[h,r]=check(low);assert(any(r(ix)==5) && all(ismember(r(ix),[0 5])));
report.lowNoiseCounterexample=struct('constant_mHz',fc,'sigma_rad',.05e-6,'seed',840731,...
    'firstFalseTrip',find(~h(ix),1),'falseTrips',nnz(~h(ix)),'packets',num);
% 连续两个值交替重放时，滞后二包重复计数应在第六包拦截。三值循环作为未覆盖反例。
dither=base;dither.common_mHz(ix)=200+mod((1:num)',2)*quantum;
[h,~]=check(dither);assert(nnz(h(ix))==5);
report.dither=struct('accepted',nnz(h(ix)),'packets',num);
cycle3=base;cycle3.common_mHz(ix)=200+mod((1:num)',3)*quantum;
[h,~]=check(cycle3);assert(all(h(ix)));
report.cycle3Counterexample=struct('accepted',nnz(h(ix)),'packets',num);
% 叠加未标记的 0.5 mrad 端点噪声。起点与结束未知，故障段仅用于离线统计。
for trial=1:65
    seed=840730+trial;wave=add84_common(s,struct('seed',seed,'sigma_rad',.5e-3));
    noisy=base;noisy.common_mHz(ix(9:32))=wave.common_mHz(ix(9:32));
    [h,~]=check(noisy);measure(trial)=exposure(h(ix),9,32); %#ok<AGROW>
    if trial==1,replay{end+1}=noisy;report.noiseExample=measure(1);end %#ok<AGROW>
end
report.noise=struct('seeds',[840731 840795],'sigma_rad',.5e-3,'runs',65,...
    'faultPackets',65*24,'unflagged',sum([measure.leaks]),'neverDetected',sum([measure.never]),...
    'initialBlindMinMax',[min([measure.blind]) max([measure.blind])],...
    'recoveryBlockedMinMax',[min([measure.recovery]) max([measure.recovery])]);
assert(report.noise.neverDetected==0);
% 原生模型仅在内存内生成。与集成图共用完全相同的子系统生成器。
replay=[replay {hard frozen quiet low dither cycle3}];
report.native=native(replay);
if ~isempty(dest)
    f=fopen(fullfile(dest,'health84b.json'),'w','n','UTF-8');assert(f>=0);
    closer=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end

function [n,b]=normal(s)
[h,~]=check(s);n=nnz(s.refStrobe);b=n-sum(h);
end
function [h,r]=check(s)
[h,r]=health84b(s.common_mHz,s.commonValid,s.commonT1,s.refStrobe,s.refT1);
assert(all(h(~s.refStrobe)==0 & r(~s.refStrobe)==0));
end
function m=exposure(h,a,b)
fault=h(a:b);first=find(~fault,1);never=isempty(first);
if never,first=numel(fault)+1;end
rest=find(h(b+1:end),1);assert(~isempty(rest));
m=struct('first',a,'last',b,'never',never,'blind',first-1,'leaks',nnz(fault),'recovery',rest-1);
end
function result=native(tracks)
m='Check84bCommonHealth';assert(~bdIsLoaded(m));new_system(m);
close=onCleanup(@()close_system(m,0)); %#ok<NASGU>
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','SaveOutput','on',...
    'OutputSaveName','yout','SaveFormat','Dataset','ReturnWorkspaceOutputs','on');
sys=[m '/Health'];add_block('built-in/Subsystem',sys,'Position',[260 100 420 360]);build84b_health(sys);
keys={'common_mHz','commonValid','commonT1','refStrobe','refT1'};
for j=1:5
    add_block('built-in/Inport',[m '/' keys{j}],'Port',num2str(j),'Position',[20 65*j 50 65*j+14]);
    add_line(m,[keys{j} '/1'],['Health/' num2str(j)],'autorouting','on');
end
for j=1:2
    key=['out' num2str(j)];
    add_block('built-in/Outport',[m '/' key],'Port',num2str(j),'Position',[520 150*j 550 150*j+14]);
    add_line(m,['Health/' num2str(j)],[key '/1'],'autorouting','on');
end
frames=0;
for k=1:numel(tracks)
    s=tracks{k};[h,r]=check(s);n=numel(h);t=(0:n-1)';ds=Simulink.SimulationData.Dataset;
    for j=1:5,ds=ds.addElement(timeseries(double(s.(keys{j})),t),keys{j});end
    in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(n-1));
    out=sim(in.setExternalInput(ds));
    assert(isequal(h,out.yout.getElement(1).Values.Data) && isequal(r,out.yout.getElement(2).Values.Data));
    frames=frames+n;
end
result=struct('runs',numel(tracks),'frames',frames,'mismatches',0);
end
