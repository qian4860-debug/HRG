function report=strict93(root,dest,previous)
% Compile every model. Optional separate source tree when staging before release.
report=audit_wa_unified_strict(root,'');
if nargin>2 && ~strcmp(root,previous)
    old=audit_wa_unified_strict(previous,'');
    assert(isempty(intersect({report.models.name},{old.models.name})));
    report.models=[old.models(:);report.models(:)];
end
[~,ix]=sort({report.models.name});report.models=report.models(ix);
report=output(report,'strictAll93.json');
sub=report;sub.models=report.models(startsWith({report.models.name},'WA93_'));
assert(numel(sub.models)==7);output(sub,'strict93.json');
function z=output(z,name)
    z.count=numel(z.models);z.blocks=sum([z.models.blocks]);z.ports=sum([z.models.ports]);
    f=fopen(fullfile(dest,name),'w','n','UTF-8');assert(f>=0);
    close=onCleanup(@()fclose(f));
    fprintf(f,'%s\n',jsonencode(z,'PrettyPrint',true));
end
end
