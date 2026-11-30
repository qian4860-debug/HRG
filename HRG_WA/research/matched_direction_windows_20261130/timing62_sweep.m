function timing62_sweep(project,folder)
% 用同一闭环观测流并行比较四种方向出口。匿名包记录候选与声明，物理真值索引单独保存。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
here=fileparts(mfilename('fullpath'));s=jsondecode(fileread(fullfile(here,'timing62_protocol.json')));
cal=jsondecode(fileread(fullfile(here,'timing62_calibration.json')));D=cal.D(:)';Z=cal.Z;
addpath(fullfile(project,'research','direction_status_blind_20261130'),'-end');
q=s.holdout;total=numel(q.angles_deg)*size(s.offset_16,1)*11*q.repetitions;
rows=cell(1,total);keys=cell(1,total);n=0;assert(gcd(43,total)==1);
for a=1:numel(q.angles_deg)
    for o=1:size(s.offset_16,1)
        [c,K,grid]=timing61_physics(project,s,q.angles_deg(a),s.offset_16(o,:),'holdout');
        for k=1:11*q.repetitions
            [index,meta]=timing61_schedule(s,k,grid);
            c.p.noise_seed=meta.seeds(1);c.p.adc_dither_seeds=meta.seeds(2:3)';
            stream=adc55_stream(c);[f,st]=adc55_fast_run(c,K,stream,false,index);clear stream
            valid=all(f(:,[7 8 10])==1,2);dt=c.frame*c.Ts;
            angle=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
            [rate,ready]=timing59_rates(f(:,1),angle,valid,dt,s.windows_s(:)');
            [numeric,direction,decl]=timing62_release(rate,ready,D,Z);
            assert(isequaln(numeric,rate(:,2)) && isequal(direction~=0,decl));
            if n==0,clock=f(:,1);else,assert(isequal(clock,f(:,1)));end
            id=mod(43*n+13,total)+1;n=n+1;
            % 四位幅值 1/2/4/8 分别对应协议中的四个方向出口，分开保存正、负声明。
            rows{id}=struct('id',id,'angle_rad',angle,'candidate_valid',valid,'rates',rate, ...
                'ready_bits',ready*[1;2;4],'positive_bits',(direction>0)*[1;2;4;8], ...
                'negative_bits',(direction<0)*[1;2;4;8],'clip_ticks',[st.adc_clip_ticks st.dac_clip_ticks]);
            meta.id=id;meta.beta_deg=q.angles_deg(a);meta.offset_16=s.offset_16(o,:);keys{id}=meta;
        end
        fprintf('HOLDOUT %d/%d\n',n,total);clear K
    end
end
saveJson(fullfile(folder,'timing62_blind.json'),struct('revision',s.revision,'t',clock,'rows',[rows{:}]));
saveJson(fullfile(folder,'timing62_key.json'),struct('revision',s.revision,'rows',[keys{:}]));
end

function saveJson(path,value)
fid=fopen(path,'w','n','UTF-8');assert(fid>=0);guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(value));
end
