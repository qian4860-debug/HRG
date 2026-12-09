function verify78_matlab(project,folder)
% 逐帧核查两条可运行算法的方向及可用状态。真值仅在Python离线诊断臂内，不传至此函数。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
root=fullfile(project,'research');addpath(fullfile(root,'causal_rate_windows_20261128'), ...
    fullfile(root,'matched_direction_windows_20261130'),fullfile(root,'prl_serial_soc_20261208'),'-end');
cal=jsondecode(fileread(fullfile(root,'prl_serial_soc_20261208','timing76_fit.json')));
sensors=jsondecode(fileread(fullfile(folder,'timing78_sensor.json')));
s=jsondecode(fileread(fullfile(folder,'timing78_score.json')));
count=0;frames=0;delta=0;
for i=1:numel(sensors)
    sensor=sensors(i);rr=s.records(strcmp({s.records.dataset},sensor.dataset));
    for j=1:12
        for name=unique({rr.source})
            [x,rf,valid,raw,meta,row]=load78_case(project,folder,sensor,j,name{1});
            n=meta.frames;tick=(0:n-1)'/1700;
            for age=0:1
                methods={'base','age'};
                z=rr([rr.angle]==row.angle & [rr.polarity]==row.polarity & strcmp({rr.source},name{1}) & strcmp({rr.method},methods{age+1}));
                assert(isscalar(z));
                [f,ok,~,~,a]=split78_estimate(x(:,1),x(:,2),x(:,3),rf,valid,raw,cal,true,1.2,logical(age));
                if ~age
                    [f0,ok0,~,~,a0]=split76_estimate(x(:,1),x(:,2),x(:,3),rf,valid,raw,cal,true,1.2);
                    assert(isequal(ok0,ok));delta=max([delta;abs(f0-f);abs(a0-a)]);
                end
                [rates,ready]=timing59_rates(tick,a,true(n,1),1/1700,[.08 .24 .48]);
                [~,directions]=timing62_release(rates,ready,meta.D(:)',meta.Z);
                d=directions(:,2);d(~ok)=0;
                hash=java.security.MessageDigest.getInstance('SHA-256');hash.update(int8(d+1+4*ok));
                key=lower(reshape(dec2hex(typecast(hash.digest(),'uint8'),2)',1,[]));
                assert(strcmp(key,z.decision_sha256),'Mismatch %s, row %d, %s, mode %d',sensor.dataset,j,name{1},age);
                count=count+1;frames=frames+n;
            end
        end
    end
    fprintf('Verified %s, %d comparisons.\n',sensor.dataset,count);
end
assert(count==1008 && delta<1e-12);
result=struct('comparisons',count,'frames',frames,'digest_mismatches',0,'baseline_max_delta',delta);
fid=fopen(fullfile(folder,'timing78_matlab.json'),'w','n','UTF-8');assert(fid>=0);
g=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(result));
end
