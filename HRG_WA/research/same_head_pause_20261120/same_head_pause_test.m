function report=same_head_pause_test(project,folder)
% 同一表头的停驱测频。直接取分时闭环 C/V 解调量，保留所有机电状态和反馈寄存器。
% 可观测量为两路 C/V 的 I/Q。机械频差及机体速率只用于构造试验和离线统计。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
old=fullfile(project,'research','three_angle_observation_20261115');
addpath(old,fullfile(project,'research','three_mode_split_20261113'),fullfile(project,'research','split_estimation_20261119'));
model='hrg_same_head_pause';
assert(~bdIsLoaded(model),'请先关闭同名模型后再重建。');
build_model(model,old,folder); closeModel=onCleanup(@()close_system(model,0)); %#ok<NASGU>
rows={}; start=1; configs=[0 0;25 0;50 0;50 -.3;50 .3];
for mode=["tdm_shared","tdm_separate"]
    for k=1:size(configs,1)
        split=configs(k,1); rate=configs(k,2);
        c=three_mode_split_config(mode,rate/1000,split/1000,28.125,5,40, ...
            struct('Cs',720e-12,'bleed_R',1/(720e-12/2e-6-1e-10),'dac_bits',40));
        c.periodicCarrier=true; L=three_angle_frame_lift(c);
        for trial=[0 0;.5 0;.5 1;1 0;1 1;1.5 0;1.5 1]'
            width=trial(1); limited=trial(2);
            simIn=Simulink.SimulationInput(model);
            for var=["c","L","pauseStart","pauseWidth","useLimiter"]
                switch var
                    case "c", val=c;
                    case "L", val=L;
                    case "pauseStart", val=start;
                    case "pauseWidth", val=width;
                    case "useLimiter", val=limited;
                end
                simIn=simIn.setVariable(char(var),val,'Workspace',model);
            end
            out=wa82_sim(simIn); a=out.liftTrace; n=c.stateCount; t=(0:size(a,1)-1)'*L.T;
            assert(size(a,1)==round(5/L.T)); u=a(:,n+(1:4)); cv=a(:,n+(5:8));
            iq=complex(cv(:,1:2),cv(:,3:4)); e=sum(abs(iq).^2,2);
            h=abs(iq(:,1)).^2-abs(iq(:,2)).^2+1i*2*real(iq(:,1).*conj(iq(:,2)));
            valid=e>=c.minEnergy & abs(h)>=c.minLinearity*e;
            if width==0
                main=three_angle_lift_run(c,L); delta=max(abs(main.trace-a),[],'all');
                assert(delta<1e-7 && main.rail_free); base=a; baseh=h; baseiq=iq;
                continue
            end
            first=round(start/L.T)+1; last=round((start+width)/L.T);
            assert(isequal(a(1:first-1,:),base(1:first-1,:)) && all(u(first:last,:)==0,'all'));
            assert(any(u(last+1,:)~=0) && all(isfinite(a),'all'));
            % 用已知的有效窗投影逐拍复算停驱、复驱两段的 C/V 峰值，防止饱和被线性模型隐藏。
            peak=0;
            for j=1:256:size(a,1)
                seg=a(j:min(j+255,end),1:n+4); peak=max(peak,max(abs(L.cvMap*seg'),[],'all'));
            end
            drive=max(hypot(u(:,1:2),u(:,3:4)),[],'all');
            rail=peak<min(c.adcMax,-c.adcMin) && drive<min(c.dacMax,-c.dacMin);
            % 在停驱期仅用已经取得的复基带，每8帧取一个样本；固定噪声只加到测频回放入口。
            ix=first:8:last; tt=t(ix)-t(first);
            rs=RandStream('mt19937ar','Seed',731);
            noise=10^(-46/20)/sqrt(2)*(randn(rs,numel(ix),2)+1i*randn(rs,numel(ix),2));
            quiet=estimate_ringdown_split(tt,iq(ix,:));
            noisy=estimate_ringdown_split(tt,iq(ix,:)+noise);
            driven=estimate_ringdown_split(tt,baseiq(ix,:)+noise);
            % 机体等效角以共同的停驱前状态为锚，相对原闭环比较。限制为未失锁、未超量程轨迹。
            dtheta=-(unwrap(angle(h))-unwrap(angle(baseh)))/(4*c.B);
            post=last+(1:round(1/L.T)); x=t(post)-mean(t(post));
            cost=1000*max(abs(dtheta)); drift=1000*(x'*dtheta(post))/(x'*x);
            if ~all(valid) || ~rail, cost=NaN; drift=NaN; end
            row=struct('mode',mode,'split_mHz',split,'truth_rate_mrad_s',rate,'pause_s',width,'limited',limited, ...
                'duration_s',c.duration,'frames',numel(t),'valid_fraction',mean(valid),'rail_free',rail, ...
                'cv_peak_V',peak,'dac_peak_V',drive,'baseline_delta',delta, ...
                'dac_limit_V',min(c.dacMax,-c.dacMin),'adc_limit_V',min(c.adcMax,-c.adcMin), ...
                'end_to_start_amp_ratio',sqrt(e(last)/e(first)), ...
                'peak_body_delta_mrad',cost,'post_1s_delta_slope_mrad_s',drift, ...
                'quiet',quiet,'noisy',noisy,'drive_on_noisy',driven);
            rows{end+1}=row; %#ok<AGROW>
        end
    end
end
report=struct('scope','unquantized same-head native force blanking, frozen mode axes; optional noise on estimator input only', ...
    'start_s',start,'baseline_angle_deg',28.125,'rows',[rows{:}]);
fid=fopen(fullfile(folder,'same_head_pause.json'),'w','n','UTF-8'); assert(fid>=0);
closer=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end

function build_model(model,~,folder)
% 模型已包含停驱开关，避免通过临时拼接改变控制时序。
file=wa82_parameters(model,folder,struct('pauseStart',1,'pauseWidth',.5,'useLimiter',1));
load_system(file);
end
