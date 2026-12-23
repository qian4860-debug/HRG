function report=audit89(dest)
% 检查整个编译图，再导出本次四图，早期验收报告不覆盖。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
root=fileparts(fileparts(mfilename('fullpath')));
report=audit_wa_unified_strict(root,'');
names={'WA89_FrameProbe','WA89_Nav_NonMux','WA89_NonMux_Joint','WA89_Probe'};
a=report.models(ismember({report.models.name},names));assert(numel(a)==4);
report.models=a;report.count=numel(a);report.blocks=sum([a.blocks]);report.ports=sum([a.ports]);
for k=[2 3]
    m=names{k};assert(~bdIsLoaded(m));load_system(fullfile(root,'final',[m '.slx']));
    cl=onCleanup(@()close_system(m,0));b=m;if k==2,b=[m '/Carrier'];end
    for id='AB'
        paths={'Piezo_CV_AFE','ADC','Skew','Deskew','Equalize','AllPass'};
        for j=2:numel(paths)
            pc=get_param([b '/Acquisition/' paths{j} id],'PortConnectivity');
            assert(strcmp(get_param(pc(1).SrcBlock,'Name'),[paths{j-1} id]));
        end
    end
    for id='xy'
        pc=get_param([b '/Drive/Analog' id],'PortConnectivity');
        assert(strcmp(get_param(pc(1).SrcBlock,'Name'),['Adjust' id]));
    end
    ws=get_param(m,'ModelWorkspace');p=case89(13,0);d=names89(p);
    for key=fieldnames(d)',assert(isequal(getVariable(ws,key{1}),d.(key{1})));end
    clear cl
end
f=fopen(fullfile(dest,'strict89.json'),'w');assert(f>=0);g=onCleanup(@()fclose(f));
fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
