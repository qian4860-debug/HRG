function archive=timing62_calibrate(project,folder)
% 用同一批独立的静止样本为两档方向窗匹配联合误宣向次数，再冻结 D 和 Z。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
here=fileparts(mfilename('fullpath'));s=jsondecode(fileread(fullfile(here,'timing62_protocol.json')));q=s.calibration;
addpath(fullfile(project,'research','direction_status_blind_20261130'),'-end');
rows={};pool=[];dt=1/s.frame_rate_Hz;
for a=1:numel(q.angles_deg)
    for o=1:size(s.offset_16,1)
        [c,K]=timing61_physics(project,s,q.angles_deg(a),s.offset_16(o,:),'calibration');
        for r=1:q.repetitions
            k=(a-1)*q.repetitions+r;seeds=q.seeds_base(:)'+k*q.seed_stride(:)';
            c.p.noise_seed=seeds(1);c.p.adc_dither_seeds=seeds(2:3)';stream=adc55_stream(c);
            [f,st]=adc55_fast_run(c,K,stream,false);clear stream
            good=all(f(:,[7 8 10])==1,2);angle=split_bias_angle(f(:,4),f(:,9),dt,c.splitCalibration,.05);
            [rate,ok]=timing59_rates(f(:,1),angle,good,dt,s.windows_s(:)');use=(1:q.frames)'>q.skip_frames;
            assert(all(ok(use,:),'all') && st.adc_clip_ticks==0 && st.dac_clip_ticks==0);
            if isempty(rows)
                [pair,pairOK]=timing59_rates(f(:,1),angle,good,dt);
                assert(isequaln(pair,rate(:,1:2)) && isequal(pairOK,ok(:,1:2)));
            end
            pool=[pool;rate(use,:)]; %#ok<AGROW>
            rows{end+1}=struct('beta_deg',q.angles_deg(a),'offset_16',s.offset_16(o,:),'rep',r, ...
                'seeds',seeds,'angle_rad',angle,'candidate_valid',good,'rates',rate); %#ok<AGROW>
        end
    end
end
n=size(pool,1);quota=floor(q.joint_false_budgets(:)'*n);rank=ceil(q.difference_quantile*n);
D=zeros(1,2);Z=zeros(2,2);counts=zeros(2,2);
for w=1:2
    delta=abs(pool(:,1)-pool(:,w+1));sorted=sort(delta);D(w)=sorted(rank);pass=delta<=D(w);
    amplitude=sort(abs(pool(pass,w+1)),'descend');
    for b=1:2
        Z(w,b)=amplitude(quota(b)+1);counts(w,b)=nnz(pass & abs(pool(:,w+1))>Z(w,b));
    end
end
assert(n==40000 && all(counts<=quota,'all'));
archive=struct('revision',s.revision,'time_s',f(:,1),'n_retained',n,'rank_D',rank,'quota',quota, ...
    'D',D,'Z',Z,'false_counts',counts,'rows',[rows{:}]);
fid=fopen(fullfile(folder,'timing62_calibration.json'),'w','n','UTF-8');assert(fid>=0);guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(archive));disp(D);disp(Z);disp(counts);
end
