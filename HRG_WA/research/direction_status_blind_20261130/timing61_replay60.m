function timing61_replay60(project,folder)
% 从上一轮已登记的三个边界帧读取两套原始速率。复用冻结方向门，统计是否仍发生跨边界差异。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
old=fullfile(project,'research','dual_window_blind_20261129');addpath(old,'-end');
x=jsondecode(fileread(fullfile(old,'timing60_scoreboard.json')));cal=jsondecode(fileread(fullfile(fileparts(mfilename('fullpath')),'timing61_calibration.json')));
rows=x.native.mismatch_frames;L=cal.limits_mrad_s(:)';
for j=1:numel(rows)
    pair=[rows(j).fast_pair(:)';rows(j).native_pair(:)'];[~,d,v]=timing61_release(pair,true(2,2),L);
    rows(j).tag_directions=d(:,4);rows(j).tag_numeric_valid=v(:,4);
end
r=struct('origin','stage60 representative ramp zero tail','original_blind_id',x.native.blind_id,'limits',L,'rows',rows);
fid=fopen(fullfile(folder,'timing61_replay60.json'),'w','n','UTF-8');assert(fid>=0);
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(r));
end
