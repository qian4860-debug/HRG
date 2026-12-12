function [waves,cal] = load81_waveforms(project)
% 一次装入 #79 四组及 #80 三组 26 状态闭环归档。不重抽噪声、不修改标定。
% waves 含离线标签。仿真时只允许将量测和参考口信号送进估计器。
if nargin<1 || isempty(project)
    project=fileparts(fileparts(fileparts(mfilename('fullpath'))));
    if ~isfolder(fullfile(project,'research','reference_guard_20261209'))
        project='G:\学习资料\HRG\HRG_WA';
    end
end
p79=fullfile(project,'research','reference_guard_20261209');
p80=fullfile(project,'research','guard_joint_rtl_20261210');
fit=fullfile(project,'research','prl_serial_soc_20261208','timing76_fit.json');
cases=fullfile(p79,'timing79_cases.json');
proto=fullfile(p79,'timing79_protocol.json');
fix80=fullfile(p80,'timing80_parity_fixtures.json');
cal=jsondecode(fileread(fit));
waves.cal=cal;
c79=jsondecode(fileread(cases));
cfg=jsondecode(fileread(proto));
c80=jsondecode(fileread(fix80));
waves.p80=p80;
waves.hz=cfg.hz;
waves.edges=cfg.motion_s(:)*cfg.hz;    % 零基左闭右开
waves.profile=cfg.motion_mrad_s(:);
assert(waves.hz==1700 && isequal(waves.edges,[0;3400;7650;11050;16150;20400]));
assert(isequal(waves.profile,[0;0.01;0;-0.01;0]));
waves.sha256=struct('timing76_fit',digest(fit),'timing79_cases',digest(cases), ...
    'timing79_protocol',digest(proto),'timing80_parity_fixtures',digest(fix80), ...
    'split80_estimate',digest(fullfile(p80,'split80_estimate.m')));
% 按名验证 #79 二进制文件，#80 文件的校验值直接取同名元数据。
frozen=struct( ...
    'timing79_s1_p1','41dfe1e23b0b2bf65cd4da7e44ec92e14fc34bf93d84e1966c5f98969b129b22', ...
    'timing79_s1_p2','9e051685b123ccdfa2d31ecb471f1ad23111467659cd5d132589673ce58267f5', ...
    'timing79_s2_p1','69b5ba4ecde5c6eef04a0e05e706636d39f4376cba8eeaa7019bb5651b7c5503', ...
    'timing79_s2_p2','0bccb98b07d53f403692574e75e22ee9683c005d8eb7d55750bf0b86963a007c');
ids=find(startsWith({c79.sensors.dataset},'timing79'));
assert(numel(ids)==4);
sets80={'b1_base','b2_real_pulse','b3_real_step'};
for k=1:7
    if k<=4
        folder=p79;
        src=c79.sensors(ids(k));
        name=src.dataset;
        caseIds=find([c79.cases.sensor]==ids(k));
        ev=c79.cases(caseIds);
        assert(numel(ev)==28 && strcmp(ev(1).kind,'clean'));
    else
        folder=p80;
        key=sets80{k-4};
        src=c80.sensors.(key);
        name=['timing80_' key];
        ev=events80(k-4);
        caseIds=1:numel(ev);
    end
    item=fullfile(folder,name);
    meta=jsondecode(fileread([item '.json']));
    assert(meta.frames==waves.edges(end) && numel(meta.rows)==12);
    assert(all([meta.rows.valid]==meta.frames) && ~any([meta.rows.clips],'all'));
    assert(isequal(src.index(:),(212:425:meta.frames-1)') && ...
        numel(src.index)==numel(src.phase) && all(isfinite(src.phase)));
    if k<=4
        expected=frozen.(name);
    else
        expected=meta.bin_sha256;
        assert(isequal(meta.motion_segments_s(:)*waves.hz,waves.edges) && ...
            isequal(meta.motion_profile_mrad_s(:),waves.profile));
    end
    [sha,bytes]=digest([item '.bin']);
    assert(strcmpi(sha,expected),'二进制波形与归档不符 %s',name);
    waves.sha256.([name '_bin'])=sha;
    waves.sha256.([name '_json'])=digest([item '.json']);
    [~,~,endian]=computer;
    data=typecast(bytes,'double');
    if endian=='B', data=swapbytes(data); end
    data=reshape(data,meta.frames,3,12);
    assert(all(isfinite(data),'all'));
    waves.sets(k)=struct('name',name,'meta',meta,'data',data,'ix',src.index(:), ...
        'phase',src.phase(:),'events',ev,'caseIds',caseIds);
end
end

function ev=events80(block)
% b1 场景编号 1 表示完整参考，2..13 与 check_timing80.py 的镜像顺序一致。
labels={'clean','real_pulse','real_step'};
ev=struct('kind',labels{block},'amp',0,'event',-1);
if block>1
    ev.event=5100; % 物理扰动时刻，参考区间右端点为 5312
    return
end
for kind={'spike','step'}
    for amp=[0.6 -0.6 1.2 -1.2 5 -5]
        ev(end+1)=struct('kind',kind{1},'amp',amp,'event',5312); %#ok<AGROW>
    end
end
end

function [sha,bytes]=digest(file)
fid=fopen(file,'rb'); assert(fid>=0,'缺少回放输入 %s',file);
c=onCleanup(@()fclose(fid)); %#ok<NASGU>
bytes=fread(fid,Inf,'*uint8');
md=java.security.MessageDigest.getInstance('SHA-256');
md.update(typecast(bytes,'int8'));
sha=lower(reshape(dec2hex(typecast(md.digest(),'uint8'),2).',1,[]));
end
