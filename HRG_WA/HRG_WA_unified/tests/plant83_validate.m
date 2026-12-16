function report=plant83_validate(project,select)
% 同一电极拓扑、相同 DAC 逐拍输入，对照原 26 状态解析 ZOH 核。
% 解析核只接收两路实际 DAC 电压和固定工况，不参与模型反馈。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,select=1:3;end
ref=fullfile(project,'HRG_WA_simulink','piezo_v10','five_electrode_20261110');
assert(isfile(fullfile(ref,'five_config.m')),'Supply the HRG_WA project directory.');
addpath(ref,fullfile(root,'Heading'),fullfile(root,'Parameter'),fullfile(root,'final'));
p=piezoHeadPara();names={'WA_DigitalGyro_Continuous','WA_DigitalGyro_TDM_NonMux','WA_DigitalGyro_TDM_Mux'};
modes={'continuous','tdm_separate','tdm_shared'};
report=struct('release',version('-release'),'frames',p.frames,'frame_ticks',p.frame,'fs',p.fs);
for k=select
    m=names{k};assert(~bdIsLoaded(m),'Please close %s before calling the test.',m);
    load_system(m);c=onCleanup(@() close_system(m,0));head=[m '/Piezo5E_Plant/'];
    paths={'Modes/X','Modes/Y','Modes/Vx','Modes/Vy','PortX/Udrv','PortY/Udrv',...
       'PortX/Vpos','PortY/Vpos','PortX/Vneg','PortY/Vneg'};
    for j=1:4
        for side='pn'
            for id='XY'
                paths{end+1}=['Port' id '/ReadoutMonitor/' side num2str(j)]; %#ok<AGROW>
            end
        end
    end
    assert(numel(find_system(m,'BlockType','Integrator'))==26);
    for i=1:26
        [s,n]=fileparts([head paths{i}]);s=strrep(s,'\','/');
        g=plant83Graph(s);g.tap(n,['state' num2str(i)],p.frame*p.stepDiv);
    end
    o=sim(m);
    for j=1:16
        data{j}=o.yout{j}.Values.Data(:); %#ok<AGROW>
        assert(all(isfinite(data{j})),'Nonfinite values');
    end
    q=struct('model',m,'blocks',numel(find_system(m,'Type','Block'))-26,...
        'solver',get_param(m,'Solver'),'energy_last',data{2}(end),'Q_last',data{3}(end),...
        'last_deg',rad2deg(data{1}(end)),'max_adc_V',max(abs([data{4};data{5}])),...
        'clip_count',sum(data{6})+sum(data{7}),'max_dac_V',max(abs([data{8};data{9}])),...
        'valid_ticks',sum(data{16}(1:end-1)));
    N=p.frame*p.frames;assert(numel(data{8})==N+1 && numel(data{9})==N+1);
    opts=struct('fs',p.fs,'B',p.B,'theta0',deg2rad(2*p.betaDeg),'Cs',p.cp,'Cds',p.cc,...
        'bleed_R',1/(p.cp/p.tauBleed-p.g0),'adc_bits',16,'dac_bits',12,'split_hz',p.splitHz);
    r=five_config(modes{k},p.omega,opts);x=r.x0;states=zeros(26,p.frames+1);states(:,1)=x;
    for j=1:N
        tick=mod(j-1,p.frame);
        if k==1||tick<800
            x=r.Ad*x+r.Bd*[data{8}(j);data{9}(j)];
        elseif tick>=1200 && tick<2800
            x=r.As*x;
        else
            x=r.Af*x;
        end
        if mod(j,p.frame)==0,states(:,j/p.frame+1)=x;end
    end
    physical=zeros(size(states));
    for j=1:26
        series=o.get(['state' num2str(j)]);
        assert(numel(series.Data)==p.frames+1 && ...
          max(abs(series.Time(:)-(0:p.frames)'*p.frame*p.Ts))<1e-12);
        physical(j,:)=series.Data(:)';
    end
    diff=abs(physical-states);
    q.max_state_error=max(diff,[],2)';
    q.max_mechanical=max(diff(1:4,:),[],'all');q.max_all=max(diff,[],'all');
    q.matched_1e6=q.max_all<1e-6;
    set_param([m '/Split_Hz'],'Value','0');
    set_param([head 'Modes/X'],'InitialCondition','1');
    set_param([head 'Modes/Y'],'InitialCondition','0');
    b=sim(m,'StopTime',num2str(2*p.frame*p.Ts,17));
    q.zero_axis_max_Y=max(abs(b.yout{11}.Values.Data));
    assert(q.zero_axis_max_Y<1e-12);
    report.(modes{k})=q;
    fprintf('%s: E %.9g beta %.9g max mechanical %.4g max all %.4g\n',m,q.energy_last,q.last_deg,q.max_mechanical,q.max_all);
    f=fopen(fullfile(root,'tests','plant83_result.json'),'w','n','UTF-8');
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));fclose(f);
    clear c
end
end
