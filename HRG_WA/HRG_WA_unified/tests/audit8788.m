function report=audit8788(dest)
% 原生模型全工程穿透编译后抽取本轮子集。额外断言唯一采集链、开关在C/V之前、未复用两轴模拟状态。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
root=fileparts(fileparts(mfilename('fullpath')));
all=audit_wa_unified_strict(root,'');names={'WA88_Settling'};
for j=1:8
    [~,~,m,shared]=case8788(j,0);
    names{end+1}=m; %#ok<AGROW>
    assert(~bdIsLoaded(m));load_system(fullfile(root,'final',[m '.slx']));cl=onCleanup(@()close_system(m,0));
    b=[m '/Acquisition'];
    for key={'Piezo_CV_AFE','ADC','AllPass'}
        a=find_system(b,'SearchDepth',1,'RegExp','on','Name',['^' key{1} '[AB]$']);
        assert(numel(a)==2-shared);
    end
    pc=get_param([b '/Piezo_CV_AFEA'],'PortConnectivity');
    assert(strcmp(get_param(pc(1).SrcBlock,'Name'),'CurrentA'));
    if shared
        q=get_param([b '/CurrentA'],'PortConnectivity');
        assert(strcmp(get_param(q(1).SrcBlock,'Name'),'PortX') && strcmp(get_param(q(2).SrcBlock,'Name'),'PortY'));
    end
    if ismember(j,[6 7])
        assert(strcmp(get_param([m '/Demod/MemoryReject'],'BlockType'),'SubSystem'));
    end
    clear cl
end
info=all.models(ismember({all.models.name},names));assert(numel(info)==9);
report=all;report.count=numel(info);report.blocks=sum([info.blocks]);report.ports=sum([info.ports]);report.models=info;
f=fopen(fullfile(dest,'strict8788.json'),'w');assert(f>=0);guard=onCleanup(@()fclose(f));
fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
