function timing60_sweep(project,folder)
% 先写匿名逐帧估计和发布掩码，再单独保存真值键。四种发布规则只读同一条观测记录。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
s=jsondecode(fileread(fullfile(fileparts(mfilename('fullpath')),'timing60_protocol.json')));
N=numel(s.angles_deg)*size(s.offset_16,1)*7*s.repeats; rows=cell(1,N);keys=cell(1,N); serial=0;
assert(gcd(29,N)==1);
for a=1:numel(s.angles_deg)
    for o=1:size(s.offset_16,1)
        [c,kernels]=timing60_physics(project,s.angles_deg(a),s.offset_16(o,:),s);dt=c.frame*c.Ts;
        for k=1:7*s.repeats
            [index,meta]=timing60_schedule(s,k);cfg=c;
            cfg.p.noise_seed=meta.seeds(1);cfg.p.adc_dither_seeds=meta.seeds(2:3)';
            stream=adc55_stream(cfg);[obs,stats]=adc55_fast_run(cfg,kernels,stream,false,index);clear stream
            valid=all(obs(:,[7 8 10])==1,2);t=obs(:,1);
            angle=split_bias_angle(obs(:,4),obs(:,9),dt,cfg.splitCalibration,.05);
            [pair,ready]=timing59_rates(t,angle,valid,dt);
            [published,ok]=timing60_publish(pair,ready,s.neutral_mrad_s);
            % 门控只能原值放行或标记无效；记录两条基线与四个发布位即可无损重建全部输出。
            assert(isequaln(published(:,1:2),pair) && isequal(published(ok(:,3),3),pair(ok(:,3),2)) && isequal(published(ok(:,4),4),pair(ok(:,4),2)));
            if serial==0,clock=t;else,assert(isequal(clock,t));end
            id=1+mod(29*serial+17,N);serial=serial+1;
            rows{id}=struct('id',id,'angle_rad',angle,'candidate_valid',valid,'rate_mrad_s',pair, ...
                'publish_bits',ok*[1;2;4;8],'adc_clip_ticks',stats.adc_clip_ticks,'dac_clip_ticks',stats.dac_clip_ticks);
            meta.id=id;meta.beta_deg=s.angles_deg(a);meta.offset_16=s.offset_16(o,:);keys{id}=meta;
        end
        fprintf('已完成 %d/%d 条盲测闭环轨迹。\n',serial,N);clear kernels
    end
end
writeJSON(fullfile(folder,'timing60_blind.json'),struct('revision',s.revision,'frame_time_s',clock,'rows',[rows{:}]));
writeJSON(fullfile(folder,'timing60_key.json'),struct('revision',s.revision,'rows',[keys{:}]));
end

function writeJSON(path,value)
fid=fopen(path,'w','n','UTF-8');assert(fid>=0);guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(value));
end
