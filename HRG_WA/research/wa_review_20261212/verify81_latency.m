function verify81_latency
% 只读加载已保存的第80号原生模型。第79号场景53的静止行采用同延迟的正常参考作对照。
% 每步代表1/1700秒。delay只改变参考到达时刻，原生模型的审核相位保持不动。
% 归档到 research/<主题>/ 后优先使用相邻的工程，以便从其他盘复现。
here=fileparts(mfilename('fullpath'));
project=fileparts(fileparts(here));
if ~isfile(fullfile(project,'research','guard_joint_rtl_20261210','hrg_wa80_native.slx'))
    project='G:\学习资料\HRG\HRG_WA';
end
p79=fullfile(project,'research','reference_guard_20261209');
p80=fullfile(project,'research','guard_joint_rtl_20261210');
cal=jsondecode(fileread(fullfile(project,'research','prl_serial_soc_20261208','timing76_fit.json')));
cases79=jsondecode(fileread(fullfile(p79,'timing79_cases.json')));
addpath(p79,p80);
mdl='hrg_wa80_native';
assert(~bdIsLoaded(mdl),'请使用独立 MATLAB 会话运行。');
load_system(fullfile(p80,[mdl '.slx']));
g=onCleanup(@()close_system(mdl,0)); %#ok<NASGU>
blocks=find_system(mdl,'LookUnderMasks','all','FollowLinks','on','Type','Block');
feval(mdl,[],[],[],'compile');
endCompile=onCleanup(@()feval(mdl,[],[],[],'term'));
ports=0;
for i=1:numel(blocks)
    p=get_param(blocks{i},'CompiledPortWidths');
    w=[p.Inport(:);p.Outport(:)];
    assert(all(w==1));
    ports=ports+numel(w);
end
clear endCompile
checks={};
for row=[1 7]
    for delay=[0 1]
        for fault=[0 1]
            ev=cases79.cases(53); src=cases79.sensors(ev.sensor);
            ev.amp=ev.amp*fault;
            [az,s3,ph,fr,valid,raw,dThr,zThr]=load79_case(project,p79,src,ev,row);
            fr=[50*ones(delay,1);fr(1:end-delay)];
            valid=[ones(delay,1);valid(1:end-delay)];
            t=(0:numel(az)-1)';
            ds=Simulink.SimulationData.Dataset;
            ds=ds.addElement(timeseries(az,t),'az4_rad');
            ds=ds.addElement(timeseries(s3,t),'s3_norm');
            ds=ds.addElement(timeseries(ph,t),'phi2_rad');
            ds=ds.addElement(timeseries(fr,t),'ref_df_mHz');
            ds=ds.addElement(timeseries(valid,t),'ref_valid');
            ds=ds.addElement(timeseries(raw,t),'raw_angle_rad');
            in=Simulink.SimulationInput(mdl);
            in=in.setModelParameter('StopTime',num2str(t(end)));
            o=sim(in.setExternalInput(ds));
            [held,ok,~,~,~,~,iso,~,~,~,~,r480,dir]=split80_estimate(az,s3,ph,fr,valid,raw,cal,true,680,zThr,dThr);
            results=o.yout;
            actual=double(results.getElement(13).Values.Data(:));
            actualIso=double(results.getElement(7).Values.Data(:));
            assert(isequal(actual,double(dir)) && isequal(actualIso,double(iso)));
            assert(isequal(double(results.getElement(2).Values.Data(:)),double(ok)));
            assert(max(abs(double(results.getElement(1).Values.Data(:))-held))<1e-9);
            assert(max(abs(double(results.getElement(12).Values.Data(:))-r480))<1e-7);
            if ~fault
                baseline=actual;
            else
                excess=(t>=3400 & actual~=0 & baseline==0);
                firstIso=find(actualIso,1)-1;
                item=struct('case_id',53,'row',row,'delay_frames',delay,'extra',nnz(excess), ...
                    'first_extra',find(excess,1)-1,'iso_frames',nnz(actualIso),'first_iso',firstIso);
                checks{end+1}=item; %#ok<AGROW>
                disp(jsonencode(item));
            end
        end
    end
end
result=struct('matlab_release',version('-release'),'slx',mdl,'compiled_blocks',numel(blocks), ...
    'compiled_scalar_ports',ports,'n_simulations',8,'n_frames',numel(az)*8,'results',[checks{:}]);
fid=fopen(fullfile(pwd,'verify81_latency.json'),'wb'); assert(fid>0);
cleanup=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(result,'PrettyPrint',true));
end
