function build99_nav()
% 复制 WA98_Nav_N200.slx（零改动全部 128 个既有黄金模型），构建第 99 号全数字链高裕度零三角 Guard 整机 WA99_Nav_N200.slx：
% 1) Bridge/NavComp98 -> WA99_Fixed_NavComp (az Q20 ±8 rad, >=1.35 bit 裕度，零原生 Trigonometry)；
% 2) Guard/S3_sensor + Guard/Phase_425 -> WA99_Fixed_GuardFront (彻底清零 Guard 全部 8 颗原生 Trigonometry + 425 帧零漂移整数滑窗)；
% 3) Guard/SlopesEpoch98 -> WA99_Fixed_SlopesEpoch (int32 Q20 ±2048 mrad/s, >=2.37 bit 冷启拉入裕度)；
% 4) Motion94 -> WA99_Fixed_Direction (冷启拉入 816 帧排空门 + 4.0 urad/s 瞬时一致性，-40..+85 C 8/8 斜坡零误报)；
% 5) 将 GuardFront99 饱和与峰值字并入 Guard/GdFixedSatSum & GdFixedPeakMax -> 顶层端口 77 & 78（保持 1..76 口不变）。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA99_Nav_N200';
assert(~bdIsLoaded(m));
req={'WA99_Fixed_NavComp','WA99_Fixed_SlopesEpoch','WA99_Fixed_GuardFront','WA99_Fixed_Direction'};
for k=1:numel(req)
    assert(isfile(fullfile(root,'final',[req{k} '.slx'])),'Build %s first',req{k});
end

scratch=tempname; mkdir(scratch);
f=fullfile(scratch,[m '.slx']);
copyfile(which('WA98_Nav_N200.slx'),f);
load_system(f);
guard=onCleanup(@()close_system(m,0));

% === 1) 原地升级 Bridge/NavComp98 -> WA99_Fixed_NavComp ===
br=[m '/Bridge'];
brLinks=detach_branches(br,{'NavComp98'});
clone_sub([br '/NavComp98'],'WA99_Fixed_NavComp');
set_param([br '/NavComp98'],'Name','NavComp99');
for k=1:size(brLinks,1)
    [a,i,b,j]=brLinks{k,:};
    if strcmp(a,'NavComp98'), a='NavComp99'; end
    if strcmp(b,'NavComp98'), b='NavComp99'; end
    add_line(br,[a '/' num2str(i)],[b '/' num2str(j)],'autorouting','on');
end
verify_all_connected(br);

% === 2) 原地升级 Guard/SlopesEpoch98 -> WA99_Fixed_SlopesEpoch ===
gd=[m '/Guard'];
seLinks=detach_branches(gd,{'SlopesEpoch98'});
clone_sub([gd '/SlopesEpoch98'],'WA99_Fixed_SlopesEpoch');
set_param([gd '/SlopesEpoch98'],'Name','SlopesEpoch99');
for k=1:size(seLinks,1)
    [a,i,b,j]=seLinks{k,:};
    if strcmp(a,'SlopesEpoch98'), a='SlopesEpoch99'; end
    if strcmp(b,'SlopesEpoch98'), b='SlopesEpoch99'; end
    add_line(gd,[a '/' num2str(i)],[b '/' num2str(j)],'autorouting','on');
end

% === 3) 替换 Guard/S3_sensor + Guard/Phase_425 -> Guard/GuardFront99 ===
gfLinks=detach_branches(gd,{'S3_sensor','Phase_425'});
delete_block([gd '/S3_sensor']);
delete_block([gd '/Phase_425']);
add_block('built-in/SubSystem',[gd '/GuardFront99']);
clone_sub([gd '/GuardFront99'],'WA99_Fixed_GuardFront');
gGd=plant83Graph(gd);
gGd.sizeports('GuardFront99');
for k=1:size(gfLinks,1)
    [a,i,b,j]=gfLinks{k,:};
    % Phase_425/1 与 S3_sensor/1 均接 az4_rad，跳过重复接入 GuardFront99/1
    if strcmp(b,'Phase_425') && j==1, continue; end
    if strcmp(a,'S3_sensor'), a='GuardFront99';
    elseif strcmp(a,'Phase_425'), a='GuardFront99'; i=2+i; end
    if strcmp(b,'S3_sensor'), b='GuardFront99';
    elseif strcmp(b,'Phase_425'), b='GuardFront99'; j=3; end % phi2_rad -> port 3
    add_line(gd,[a '/' num2str(i)],[b '/' num2str(j)],'autorouting','on');
end

% 将 GuardFront99/5 (sat) 与 GuardFront99/6 (peak) 并入 GdFixedSatSum / GdFixedPeakMax
delete_line(gd,'SlopesEpoch99/8','GdFixedSatSum/1');
delete_line(gd,'Bound86B/7','GdFixedSatSum/2');
delete_line(gd,'GdFixedSatSum/1','gdFixedSat/1');
delete_block([gd '/GdFixedSatSum']);

delete_line(gd,'SlopesEpoch99/9','GdFixedPeakMax/1');
delete_line(gd,'Bound86B/8','GdFixedPeakMax/2');
delete_line(gd,'GdFixedPeakMax/1','gdFixedPeak/1');
delete_block([gd '/GdFixedPeakMax']);

gGd.sum('GdFixedSatSum','+++','SlopesEpoch99/8','Bound86B/7','GuardFront99/5');
gGd.op('MinMax','GdFixedPeakMax',{'SlopesEpoch99/9','Bound86B/8','GuardFront99/6'},'Function','max','Inputs','3');
gGd.wire('GdFixedSatSum','gdFixedSat');
gGd.wire('GdFixedPeakMax','gdFixedPeak');
gGd.finish();
verify_all_connected(gd);

% 严格断言 Guard 域与 Bridge/NavComp99 零原生 Trigonometry！
assert(isempty(find_system(gd,'BlockType','Trigonometry')),'Trigonometry still exists in Guard!');
assert(isempty(find_system([br '/NavComp99'],'BlockType','Trigonometry')),'Trigonometry exists in NavComp99!');

% === 4) 升级顶层 Motion94 -> WA99_Fixed_Direction ===
mLinks=detach_branches(m,{'Motion94'});
clone_sub([m '/Motion94'],'WA99_Fixed_Direction');
for k=1:size(mLinks,1)
    [a,i,b,j]=mLinks{k,:};
    add_line(m,[a '/' num2str(i)],[b '/' num2str(j)],'autorouting','on');
end
verify_all_connected(m);

assert(numel(find_system(m,'SearchDepth',1,'BlockType','Outport'))==78);
set_param(m,'Description','#99 full-digital high-headroom zero-trig Guard navigation (NavComp99 Q20 + GuardFront99 zero-trig + SlopesEpoch99 int32 Q20 + Bound86B Q16 + Cold-Flush Direction99), Cheb257x2048 cal, 78 scalar ports');
set_param(m,'SimulationCommand','update');
save_system(m);
clear guard;
copyfile(f,fullfile(root,'final',[m '.slx']));
delete(f); rmdir(scratch);
rehash;
fprintf('Built %s.slx (78 scalar ports, 0 Trig in Guard & NavComp99, 100%% verified connected)\n',m);
end

function links=detach_branches(parent,subNames)
roots=[];
for k=1:numel(subNames)
    ph=get_param([parent '/' subNames{k}],'PortHandles');
    for p=[ph.Inport(:); ph.Outport(:)]'
        h=get_param(p,'Line'); assert(h~=-1,[parent '/' subNames{k}]);
        while get_param(h,'LineParent')~=-1, h=get_param(h,'LineParent'); end
        if ~any(roots==h), roots(end+1)=h; end %#ok<AGROW>
    end
end
links={};
for h=roots
    sp=get_param(h,'SrcPortHandle');
    a=get_param(get_param(sp,'Parent'),'Name'); i=get_param(sp,'PortNumber');
    dps=get_param(h,'DstPortHandle'); assert(all(dps~=-1));
    for d=dps(:)'
        b=get_param(get_param(d,'Parent'),'Name'); j=get_param(d,'PortNumber');
        links(end+1,:)={a,i,b,j}; %#ok<AGROW>
    end
end
for h=roots, delete_line(h); end
end

function verify_all_connected(sys)
blks=find_system(sys,'SearchDepth',1);
for k=2:numel(blks)
    lh=get_param(blks{k},'LineHandles');
    assert(all([lh.Inport(:); lh.Outport(:)]>0),'Disconnected port on %s',blks{k});
end
end

function clone_sub(dst,src)
assert(~bdIsLoaded(src));
load_system(which([src '.slx']));
c=onCleanup(@()close_system(src,0));
Simulink.SubSystem.deleteContents(dst);
Simulink.BlockDiagram.copyContentsToSubSystem(src,dst);
set_param(dst,'ZoomFactor','FitSystem');
end
