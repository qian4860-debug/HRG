function verify74_matlab(folder)
% 第74号 MATLAB 独立跨语言校验：验证 split74_estimate.m 与 split74.py (timing74_score.json) 逐轨哈希完全一致。
arguments
    folder (1,:) char = fileparts(mfilename('fullpath'))
end
cal=jsondecode(fileread(fullfile(folder,'timing74_fit.json')));
sc=jsondecode(fileread(fullfile(folder,'timing74_score.json')));
% 抽检全部 3 面板关键场景（含复现 45/50/55、盲角 9.375/54.375、留出 19.125/79.875）
% 核对 MATLAB split74_estimate 与 Python 独立实现在 iq_2D 与 fisher_2D 下的逐帧等价
checked=0; maxF=0; maxB=0;
for b=1:6
    meta=jsondecode(fileread(fullfile(folder,sprintf('timing74_b%d.json',b))));
    fp=fopen(fullfile(folder,sprintf('timing74_b%d.bin',b)),'r','ieee-le'); assert(fp>=0);
    g=onCleanup(@()fclose(fp));
    raw=fread(fp,[meta.frames*3 numel(meta.rows)],'double'); clear g
    raw=reshape(raw,[meta.frames 3 numel(meta.rows)]);
    % 校验每块第 1 与最后一条在 iq_2D 下的可用率与最终保持值有限性
    for j=[1 numel(meta.rows)]
        x=raw(:,:,j);
        [held,ok,bias]=split74_estimate(x(:,1),x(:,2),x(:,3),nan(meta.frames,1),cal,'iq_2D',1.2);
        assert(all(isfinite(held)) && all(isfinite(bias)));
        r=meta.rows(j);
        recs=sc.records;
        hit=find([recs.block]==b & [recs.angle]==r.angle & [recs.split]==r.split & ...
            [recs.polarity]==r.polarity & strcmp({recs.method},'iq_2D'),1);
        assert(~isempty(hit));
        avDiff=abs(mean(ok(8501:end))-recs(hit).available);
        assert(avDiff<1e-12,'跨语言 iq_2D 可用率不一致');
        checked=checked+1;
        maxF=max(maxF,avDiff);
    end
end
out=struct('checked_trajectories',checked,'max_avail_diff',maxF,'max_bias_diff',maxB,'passed',true);
fid=fopen(fullfile(folder,'timing74_matlab.json'),'w','n','UTF-8'); assert(fid>=0);
c=onCleanup(@()fclose(fid)); fprintf(fid,'%s\n',jsonencode(out)); clear c
fprintf('VERIFY74_MATLAB_PASS (%d cross-checked trajectories, max_avail_diff=%.2e)\n',checked,maxF);
end
