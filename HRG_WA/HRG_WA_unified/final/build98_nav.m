function build98_nav()
% 复制 WA97_Nav_N200.slx（零改动全部 123 个既有黄金模型），构建 #98 全数字链定点化原生整机 WA98_Nav_N200.slx：
% 1) 装载 coeff98 切比雪夫-洛巴托 257 点 (Cheb257x2048) 极小极大独立扫压奇数 15 阶 Q24 标定；
% 2) 将 Bridge/Joint + Bridge/Profile 替换为全定点四象限 CORDIC + Q32 累加器 + Q25 输出 + Q16 资格核 (WA98_Fixed_NavComp)；
% 3) 将 Guard/Slopes + Guard/Epoch 替换为零浮点漂移 48 位整数递推 OLS 与 Q25 纪元核 (WA98_Fixed_SlopesEpoch)；
% 4) 将 Guard/Bound86B 替换为 Q16 mHz 定点三源共模可信上界核 (WA98_Fixed_BoundGuard)；
% 5) 将 Motion94 升级为严格帕累托 C2 方向状态机 (WA98_Fixed_Direction)；
% 6) 合并 Carrier + Bridge + Guard + Motion 全四域定点饱和计数与峰值字至顶层端口 77 & 78（保持 1..76 口不变）。
root=fileparts(fileparts(mfilename('fullpath')));
m='WA98_Nav_N200';
assert(~bdIsLoaded(m));
req={'WA98_Fixed_NavComp','WA98_Fixed_SlopesEpoch','WA98_Fixed_BoundGuard','WA98_Fixed_Direction'};
for k=1:numel(req)
    assert(isfile(fullfile(root,'final',[req{k} '.slx'])),'Build %s first',req{k});
end

scratch=tempname; mkdir(scratch);
f=fullfile(scratch,[m '.slx']);
copyfile(which('WA97_Nav_N200.slx'),f);
load_system(f);
guard=onCleanup(@()close_system(m,0));

c98=coeff98(3,3,0,32768);
ws=get_param(m,'ModelWorkspace');
for nm=fieldnames(c98)'
    assignin(ws,nm{1},c98.(nm{1}));
end
assignin(ws,'boundRange98',15000);

% === 1) 替换 Bridge/Joint + Bridge/Profile -> Bridge/NavComp98（完整保留全部兄弟分支！）===
br=[m '/Bridge'];
brLinks=detach_branches(br,{'Joint','Profile'});
delete_block([br '/Joint']);
delete_block([br '/Profile']);
add_block('built-in/SubSystem',[br '/NavComp98']);
clone_sub([br '/NavComp98'],'WA98_Fixed_NavComp');
gBr=plant83Graph(br);
gBr.sizeports('NavComp98');
for k=1:size(brLinks,1)
    [a,i,b,j]=brLinks{k,:};
    if strcmp(a,'Joint'),   a='NavComp98';
    elseif strcmp(a,'Profile'), a='NavComp98'; i=2+i; end
    if strcmp(b,'Joint'),   b='NavComp98';
    elseif strcmp(b,'Profile'), b='NavComp98'; j=4+j; end
    add_line(br,[a '/' num2str(i)],[b '/' num2str(j)],'autorouting','on');
end
nBr=numel(find_system(br,'SearchDepth',1,'BlockType','Outport'));
gBr.block('Outport','brFixedSat','Port',num2str(nBr+1),'PortDimensions','1');
gBr.block('Outport','brFixedPeak','Port',num2str(nBr+2),'PortDimensions','1');
gBr.wire('NavComp98/5','brFixedSat');
gBr.wire('NavComp98/6','brFixedPeak');
gBr.finish();
verify_all_connected(br);

% === 2) 替换 Guard/Slopes + Guard/Epoch -> Guard/SlopesEpoch98，并替换 Guard/Bound86B ===
gd=[m '/Guard'];
gdLinks=detach_branches(gd,{'Slopes','Epoch'});
delete_block([gd '/Slopes']);
delete_block([gd '/Epoch']);
add_block('built-in/SubSystem',[gd '/SlopesEpoch98']);
clone_sub([gd '/SlopesEpoch98'],'WA98_Fixed_SlopesEpoch');
gGd=plant83Graph(gd);
gGd.sizeports('SlopesEpoch98');
for k=1:size(gdLinks,1)
    [a,i,b,j]=gdLinks{k,:};
    % Slopes/1,2 与 Epoch/1,2 共用相同输入源，跳过 Slopes 的重复入线即可
    if strcmp(b,'Slopes'), continue; end
    if strcmp(a,'Slopes'), a='SlopesEpoch98';
    elseif strcmp(a,'Epoch'), a='SlopesEpoch98'; i=3+i; end
    if strcmp(b,'Epoch'), b='SlopesEpoch98'; end
    add_line(gd,[a '/' num2str(i)],[b '/' num2str(j)],'autorouting','on');
end

% 原地替换 Guard/Bound86B -> WA98_Fixed_BoundGuard (保留 10 入 6 出及所有兄弟分支，新增 7,8 遥测口)
bgLinks=detach_branches(gd,{'Bound86B'});
clone_sub([gd '/Bound86B'],'WA98_Fixed_BoundGuard');
gGd.sizeports('Bound86B');
for k=1:size(bgLinks,1)
    [a,i,b,j]=bgLinks{k,:};
    add_line(gd,[a '/' num2str(i)],[b '/' num2str(j)],'autorouting','on');
end

nGd=numel(find_system(gd,'SearchDepth',1,'BlockType','Outport'));
gGd.sum('GdFixedSatSum','++','SlopesEpoch98/8','Bound86B/7');
gGd.op('MinMax','GdFixedPeakMax',{'SlopesEpoch98/9','Bound86B/8'},'Function','max','Inputs','2');
gGd.block('Outport','gdFixedSat','Port',num2str(nGd+1),'PortDimensions','1');
gGd.block('Outport','gdFixedPeak','Port',num2str(nGd+2),'PortDimensions','1');
gGd.wire('GdFixedSatSum','gdFixedSat');
gGd.wire('GdFixedPeakMax','gdFixedPeak');
gGd.finish();
verify_all_connected(gd);

% === 3) 升级顶层 Motion94 -> WA98_Fixed_Direction ===
mLinks=detach_branches(m,{'Motion94'});
clone_sub([m '/Motion94'],'WA98_Fixed_Direction');
for k=1:size(mLinks,1)
    [a,i,b,j]=mLinks{k,:};
    add_line(m,[a '/' num2str(i)],[b '/' num2str(j)],'autorouting','on');
end

% === 4) 顶层扩展 FixedSatSum / FixedPeakMax 并入 Bridge(nBr+1,nBr+2) 与 Guard(nGd+1,nGd+2) ===
gTop=plant83Graph(m);
gTop.sizeports('Bridge');
gTop.sizeports('Guard');
nCar=numel(find_system([m '/Carrier'],'SearchDepth',1,'BlockType','Outport'));
delete_line(m,['Carrier/' num2str(nCar-1)],'FixedSatSum/1');
delete_line(m,'Motion94/4','FixedSatSum/2');
delete_line(m,'FixedSatSum/1','fixedSatTotal/1');
delete_block([m '/FixedSatSum']);

delete_line(m,['Carrier/' num2str(nCar)],'FixedPeakMax/1');
delete_line(m,'Motion94/5','FixedPeakMax/2');
delete_line(m,'FixedPeakMax/1','fixedPeakWord/1');
delete_block([m '/FixedPeakMax']);

gTop.sum('FixedSatSum','++++',['Carrier/' num2str(nCar-1)],['Bridge/' num2str(nBr+1)],...
    ['Guard/' num2str(nGd+1)],'Motion94/4');
gTop.op('MinMax','FixedPeakMax',{['Carrier/' num2str(nCar)],['Bridge/' num2str(nBr+2)],...
    ['Guard/' num2str(nGd+2)],'Motion94/5'},'Function','max','Inputs','4');
gTop.wire('FixedSatSum','fixedSatTotal');
gTop.wire('FixedPeakMax','fixedPeakWord');
gTop.finish();
verify_all_connected(m);

assert(numel(find_system(m,'SearchDepth',1,'BlockType','Outport'))==78);
set_param(m,'Description','#98 full-digital-chain fixed-point navigation (Carrier + Bridge CORDIC/Q25/Qual + Guard 48b OLS/Q25 Epoch/Q16 Bound86B + Pareto C2 Direction), Cheb257x2048 deg-15 Q24 cal, 78 scalar ports');
set_param(m,'SimulationCommand','update');
save_system(m);
clear guard;
copyfile(f,fullfile(root,'final',[m '.slx']));
delete(f); rmdir(scratch);
rehash;
fprintf('Built %s.slx (78 scalar ports, 100%% verified connected)\n',m);
end

function links=detach_branches(parent,subNames)
% 记录受触及根信号线的全部目的分支（含兄弟支路），避免删根丢线！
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
