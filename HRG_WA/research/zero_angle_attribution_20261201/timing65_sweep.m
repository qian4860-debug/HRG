function timing65_sweep(project,folder,part)
% 七初角成对实验与独立弱速留出。每个随机种子在所有待比较工况上产生相同的原始扰动序列。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    part (1,1) string {mustBeMember(part,["grid","holdout","all"])}="all"
end
s=jsondecode(fileread(fullfile(folder,'timing65_protocol.json')));
table=jsondecode(fileread(fullfile(folder,'timing65_training.json')));
stage62=fullfile(project,'research','matched_direction_windows_20261130');
g=jsondecode(fileread(fullfile(stage62,'timing62_calibration.json')));D=g.D(:)';Z=g.Z;
if part~="holdout"
    for split=s.physical_splits_Hz(:)'
        angles=s.angles_deg(:)';cfg=cell(size(angles));kernels=cell(size(angles));
        for a=1:numel(angles)
            [cfg{a},kernels{a}]=timing65_setup(project,s,angles(a),split,0,s.paired_seeds(1,:));
        end
        rows={};
        for rep=1:size(s.paired_seeds,1)
            seed=s.paired_seeds(rep,:);c=cfg{1};c.p.noise_seed=seed(1);c.p.adc_dither_seeds=seed(2:3)';
            stream=adc55_stream(c);
            for a=1:numel(angles)
                for mode=string(s.arms(:))'
                    if mode=="clean" && rep>1,continue;end
                    row=runOne(cfg{a},kernels{a},stream,seed,mode,s,table,D,Z,split);
                    row.beta_deg=angles(a);row.rep=rep;row.speed_mrad_s=0;rows{end+1}=row; %#ok<AGROW>
                end
            end
            clear stream
            fprintf('Physical %.0f mHz paired seed %d, %d trajectories.\n',split*1000,rep,numel(rows));
        end
        saveRows(folder,s,rows,sprintf('timing65_observations_%d.json',round(split*1000)));
    end
end
if part~="grid"
    rows={};angles=s.holdout_angles_deg(:)';speeds=s.holdout_speeds_mrad_s(:)';
    for rep=1:size(s.holdout_seeds,1)
        seed=s.holdout_seeds(rep,:);
        for beta=angles
            for speed=speeds
                [c,K]=timing65_setup(project,s,beta,.05,speed,seed);
                if ~exist('stream','var'),stream=adc55_stream(c);end
                row=runOne(c,K,stream,seed,"both",s,table,D,Z,.05);
                row.beta_deg=beta;row.rep=rep;row.speed_mrad_s=speed;rows{end+1}=row; %#ok<AGROW>
            end
        end
        clear stream
    end
    saveRows(folder,s,rows,'timing65_holdout.json');
end
end

function row=runOne(c,K,stream,seed,mode,s,table,D,Z,split)
% 每条轨迹只跑一次机电闭环，三个频差补偿输出在完全相同的 ADC 观察上计算。
c.p.noise_seed=seed(1);c.p.adc_dither_seeds=seed(2:3)';
c.p.adc_noise_rms=c.p.adc_noise_rms*ismember(mode,["noise","both"]);
c.p.adc_dither_lsb_rms=c.p.adc_dither_lsb_rms*ismember(mode,["dither","both"]);
[f,st]=adc55_fast_run(c,K,stream,false);dt=c.frame*c.Ts;good=all(f(:,[5:8 10])==1,2);
assert(size(f,1)==s.frames && all(good) && ~st.adc_clip_ticks && ~st.dac_clip_ticks);
raw=f(:,9);az=f(:,4);data=[raw,split_bias_angle(az,raw,dt,c.splitCalibration,0), ...
    split_bias_angle(az,raw,dt,c.splitCalibration,.05)];
means=zeros(4,3,3);plus=zeros(4,8);minus=plus;outside=zeros(4,1);
for k=1:3
    [rates,ready]=timing59_rates(f(:,1),data(:,k),good,dt,s.windows_s(:)');
    matched=k==2+(split~=0);
    if matched
        [v,base,alt,~,inRange]=timing65_direction(rates,ready,az,table,D,Z);
        dirs=[base alt];assert(isequaln(v,rates(:,2)));
    end
    for e=1:4
        ix=(s.epoch_starts_frame0(e)+1):s.epoch_stops_frame0_exclusive(e);
        assert(all(ready(ix,:),'all'));means(e,:,k)=mean(rates(ix,:),1);
        if matched
            plus(e,:)=sum(dirs(ix,:)>0);minus(e,:)=sum(dirs(ix,:)<0);outside(e)=nnz(~inRange(ix));
        end
    end
end
row=struct('split_Hz',split,'arm',mode,'seeds',seed,'noise_V',c.p.adc_noise_rms,'dither_LSB',c.p.adc_dither_lsb_rms, ...
    'obs',f(:,[2 3 4 9]),'min_margin_V',st.min_margin_V,'clip_ticks',[st.adc_clip_ticks st.dac_clip_ticks], ...
    'valid_frames',nnz(good),'B',c.B,'means_mrad_s',means,'positive',plus,'negative',minus,'outside',outside);
end

function saveRows(folder,s,rows,name)
path=fullfile(folder,name);temp=[tempname(folder) '.json'];fid=fopen(temp,'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('revision',s.revision,'rows',[rows{:}])));clear guard
[ok,msg]=movefile(temp,path,'f');assert(ok,msg);
end
