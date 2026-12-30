function report=strict96(root,dest,extra)
% 全仓逐模型编译，核验原有模型统计及新增模型标量口。
% Full compilation on disk. An optional staging root contains only new models.
if nargin<1,root=fileparts(fileparts(mfilename('fullpath')));end
if nargin<2,dest=fullfile(root,'tests');end
report=audit_wa_unified_strict(root,'');
if nargin>2 && ~isempty(extra)
    b=audit_wa_unified_strict(extra,'');assert(strcmp(report.release,b.release));
    report.models=[report.models(:);b.models(:)]';
end
names={report.models.name};assert(numel(unique(names))==numel(names));
[~,ix]=sort(names);report.models=report.models(ix);
report=totals(report);assert(report.count>=119);
old=jsondecode(fileread(fullfile(root,'tests','strictAll95.json')));
assert(numel(old.models)==116);
for i=1:116
    a=old.models(i);b=report.models(strcmp({report.models.name},a.name));
    assert(isscalar(b)&&isequal([a.blocks a.ports a.inputs a.outputs],[b.blocks b.ports b.inputs b.outputs]),a.name);
end
new=report;new.models=new.models(startsWith({new.models.name},'WA96_'));new=totals(new);
assert(new.count+116==report.count && report.forbidden+report.matrix_gains+report.non_scalar==0);
emit(report,fullfile(dest,'strictAll96.json'));emit(new,fullfile(dest,'strict96.json'));
fprintf('Strict %d total, %d new, %d blocks, %d scalar ports.\n',report.count,new.count,report.blocks,report.ports);
end
function z=totals(z)
z.count=numel(z.models);z.blocks=sum([z.models.blocks]);z.ports=sum([z.models.ports]);
end
function emit(z,name)
f=fopen(name,'w','n','UTF-8');assert(f>=0);cl=onCleanup(@()fclose(f));
fprintf(f,'%s\n',jsonencode(z,'PrettyPrint',true));
end
