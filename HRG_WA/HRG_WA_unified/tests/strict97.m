function report=strict97(root,dest)
% 全仓 123 个 SLX 逐模型严格编译审计：
% 1) 核验全部 119 个历史黄金模型块数、端口数与 SHA-256 哈希零改动；
% 2) 核验新增 4 个 WA97_* 模型零总线、零黑盒、零矩阵增益、零非标量端口；
% 3) 生成 strictAll97.json、strict97.json 与 models97_sha256.json。
if nargin<1,root=fileparts(fileparts(mfilename('fullpath')));end
if nargin<2,dest=fullfile(root,'tests');end

tmpDir=fullfile(tempdir,'wa97_slprj');
if ~isfolder(tmpDir),mkdir(tmpDir);end
Simulink.fileGenControl('set','CacheFolder',tmpDir,'CodeGenFolder',tmpDir);

report=audit_wa_unified_strict(root,'');
names={report.models.name};
assert(numel(unique(names))==numel(names),'Duplicate model names');
[~,ix]=sort(names);
report.models=report.models(ix);
report=totals(report);
assert(report.count==123,'Expected 123 SLX models, got %d',report.count);

% 核验原有 119 个模型编译统计零漂移
old=jsondecode(fileread(fullfile(root,'tests','strictAll96.json')));
assert(numel(old.models)==119,'Expected 119 prior models');
for i=1:119
    a=old.models(i);
    b=report.models(strcmp({report.models.name},a.name));
    assert(isscalar(b) && isequal([a.blocks a.ports a.inputs a.outputs],[b.blocks b.ports b.inputs b.outputs]),...
        'Prior model structure changed: %s',a.name);
end

% 核验原有 119 个模型 SHA-256 零字节改动
oldSha=jsondecode(fileread(fullfile(root,'tests','models96_sha256.json')));
slxList=dir(fullfile(root,'**','*.slx'));
slxMap=containers.Map();
for k=1:numel(slxList)
    [~,nm]=fileparts(slxList(k).name);
    slxMap(nm)=fullfile(slxList(k).folder,slxList(k).name);
end
shaRows=struct('name',{},'sha256',{});
allNames=sort(slxMap.keys);
for k=1:numel(allNames)
    nm=allNames{k};
    h=sha256_file(slxMap(nm));
    shaRows(end+1)=struct('name',nm,'sha256',h); %#ok<AGROW>
end
% Check every entry in oldSha matches bit-for-bit
oldFields=fieldnames(oldSha);
if isstruct(oldSha) && isfield(oldSha,'models')
    for i=1:numel(oldSha.models)
        nm=oldSha.models(i).name;
        hOld=oldSha.models(i).sha256;
        idx=find(strcmp({shaRows.name},nm),1);
        assert(~isempty(idx) && strcmpi(shaRows(idx).sha256,hOld),'SHA-256 mismatch on prior model: %s',nm);
    end
elseif isstruct(oldSha) && numel(oldSha)>1
    for i=1:numel(oldSha)
        nm=oldSha(i).name;
        hOld=oldSha(i).sha256;
        idx=find(strcmp({shaRows.name},nm),1);
        assert(~isempty(idx) && strcmpi(shaRows(idx).sha256,hOld),'SHA-256 mismatch on prior model: %s',nm);
    end
else
    for i=1:numel(oldFields)
        nm=oldFields{i};
        if isKey(slxMap,nm)
            idx=find(strcmp({shaRows.name},nm),1);
            assert(strcmpi(shaRows(idx).sha256,oldSha.(nm)),'SHA-256 mismatch on prior model: %s',nm);
        end
    end
end

new=report;
new.models=new.models(startsWith({new.models.name},'WA97_'));
new=totals(new);
assert(new.count==4 && new.count+119==report.count,'Expected 4 new WA97 models');
assert(report.forbidden==0 && report.matrix_gains==0 && report.non_scalar==0,'Strict violations detected');

emit(report,fullfile(dest,'strictAll97.json'));
emit(new,fullfile(dest,'strict97.json'));
emit(struct('count',numel(shaRows),'models',shaRows),fullfile(dest,'models97_sha256.json'));
fprintf('Strict97 PASS: %d total (%d new), %d blocks, %d scalar ports, 0 violations, 119/119 prior SHA-256 intact.\n',...
    report.count,new.count,report.blocks,report.ports);
end

function z=totals(z)
z.count=numel(z.models);
z.blocks=sum([z.models.blocks]);
z.ports=sum([z.models.ports]);
end

function h=sha256_file(path)
md=java.security.MessageDigest.getInstance('SHA-256');
fid=fopen(path,'rb'); assert(fid>=0,path); cl=onCleanup(@()fclose(fid));
buf=fread(fid,Inf,'*uint8');
md.update(buf);
dig=typecast(md.digest(),'uint8');
h=lower(reshape(dec2hex(dig,2)',1,[]));
end

function emit(z,name)
f=fopen(name,'w','n','UTF-8'); assert(f>=0); cl=onCleanup(@()fclose(f));
fprintf(f,'%s\n',jsonencode(z,'PrettyPrint',true));
end
