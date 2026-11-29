function timing61_sweep(project,folder)
% 对同一闭环轨迹并行评价四个发布接口。匿名记录不含物理转速、反转时刻或工况名称。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
here=fileparts(mfilename('fullpath'));s=jsondecode(fileread(fullfile(here,'timing61_protocol.json')));
cal=jsondecode(fileread(fullfile(here,'timing61_calibration.json')));limits=cal.limits_mrad_s(:)';
q=s.holdout;total=numel(q.angles_deg)*size(s.offset_16,1)*11*q.repetitions;assert(gcd(37,total)==1);
rows=cell(1,total);keys=cell(1,total);n=0;
for a=1:numel(q.angles_deg)
    for o=1:size(s.offset_16,1)
        [c,K,grid]=timing61_physics(project,s,q.angles_deg(a),s.offset_16(o,:),'holdout');
        for k=1:11*q.repetitions
            [index,meta]=timing61_schedule(s,k,grid);c.p.noise_seed=meta.seeds(1);c.p.adc_dither_seeds=meta.seeds(2:3)';
            stream=adc55_stream(c);[f,stats]=adc55_fast_run(c,K,stream,false,index);clear stream
            valid=all(f(:,[7 8 10])==1,2);angle=split_bias_angle(f(:,4),f(:,9),c.frame*c.Ts,c.splitCalibration,.05);
            [pair,ready]=timing59_rates(f(:,1),angle,valid,c.frame*c.Ts);
            [value,dir,valueOK,dirOK]=timing61_release(pair,ready,limits);
            assert(isequaln(value(:,4),pair(:,2)) && isequal(dir(:,3),dir(:,4)) && all(dir(~dirOK)==0));
            if n==0,clock=f(:,1);else,assert(isequal(clock,f(:,1)));end
            id=mod(37*n+31,total)+1;n=n+1;
            rows{id}=struct('id',id,'angles_rad',angle,'candidate_valid',valid,'rate_pair',pair, ...
                'numeric_bits',valueOK*[1;2;4;8],'direction_bits',dirOK*[1;2;4;8], ...
                'clip_ticks',[stats.adc_clip_ticks,stats.dac_clip_ticks]);
            meta.id=id;meta.beta_deg=q.angles_deg(a);meta.offset_16=s.offset_16(o,:);keys{id}=meta;
        end
        fprintf('HOLDOUT %d/%d\n',n,total);clear K
    end
end
saveJson(fullfile(folder,'timing61_blind.json'),struct('revision',s.revision,'limits',limits,'t',clock,'rows',[rows{:}]));
saveJson(fullfile(folder,'timing61_key.json'),struct('revision',s.revision,'rows',[keys{:}]));
end

function saveJson(path,x)
fid=fopen(path,'w','n','UTF-8');assert(fid>=0);guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(x));
end
