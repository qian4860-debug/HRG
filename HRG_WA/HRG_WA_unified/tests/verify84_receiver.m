function report=verify84_receiver(dest)
% 独立接收器测试。临时空模型只供验算，关闭时不保存。传入空字符串可禁止写入 JSON。
here=fileparts(mfilename('fullpath'));if nargin<1,dest=fullfile(here,'rx84.json');end
old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
addpath(fullfile(fileparts(here),'readout')); m='WA84_Rx_Check';
assert(~bdIsLoaded(m));new_system(m);shutdown=onCleanup(@()close_system(m,0)); %#ok<NASGU>
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','SaveOutput','on','OutputSaveName','yout',...
    'SaveFormat','Dataset','ReturnWorkspaceOutputs','on');
ws=get_param(m,'ModelWorkspace');assignin(ws,'origin',212);assignin(ws,'minSplit',0);assignin(ws,'maxSplit',60);
r=[m '/Receiver'];add_block('built-in/Subsystem',r);build84_receiver(r);
for j=1:7
    k=num2str(j);add_block('built-in/Inport',[m '/in' k],'Port',k);
    add_block('built-in/Outport',[m '/out' k],'Port',k);
    add_line(m,['in' k '/1'],['Receiver/' k]);add_line(m,['Receiver/' k],['out' k '/1']);
end
types=get_param(find_system(r,'Type','Block'),'BlockType');
assert(~any(ismember(types,{'Product','Gain','Math','Fcn','Rounding','LookupNDDirect'})));
report=struct('release',version('-release'),'cases',0,'frames',0,'maxAbs',0);
for j=1:3
    offsets=[0 65534 0];origins=[212 0 137];lo=[0 0 44];hi=[60 60 56];
    q=offsets(j);origin=origins(j);offset=425*q;
    % 只预置回卷前两个窗口的本地时钟，之后全部增量运行。
    assignin(ws,'origin',origin);assignin(ws,'minSplit',lo(j));assignin(ws,'maxSplit',hi(j));
    set_param([r '/Clock425/tickZ'],'InitialCondition',num2str(offset));
    set_param([r '/Clock425/endZ'],'InitialCondition',num2str(offset+origin));
    set_param([r '/Clock425/seqZ'],'InitialCondition',num2str(q));
    right=origin+425*(1:12);n=right(end)+600;t=(0:n-1)';d=zeros(n,7);
    d(:,1)=50;d(:,2)=1;d(:,7)=1;
    % 以下各行依次为窗口号、到达时延、载荷、有效、源状态、序号偏差、端点偏差。
    packets=[1 -1 49 1 1 0 0;1 0 lo(j) 1 1 0 0;1 1 49 1 1 0 0;...
        2 20 hi(j) 1 1 0 0;3 0 49 0 1 0 0;3 1 51 1 1 0 0;...
        5 0 50 1 1 0 0;7 0 50 1 1 1 0;7 20 50 1 1 0 0;...
        8 0 50 1 0 0 0;8 1 50 1 1 0 0;9 21 50 1 1 0 0;...
        10 0 hi(j)+1 1 1 0 0;11 0 45 1 1 0 0;12 1 46 1 1 0 -1;...
        12 2 46 1 1 0 0];
    for a=packets'
        k=a(1);i=right(k)+a(2)+1;stamp=offset+right(k)+a(7);
        d(i,:)=[a(3) a(4) 1 mod(q+k+a(6),65536) stamp-425 stamp a(5)];
    end
    [v,l,g,b,c,tick,e]=receive84(d(:,1),d(:,2),d(:,3),d(:,4),d(:,5),d(:,6),d(:,7),origin,lo(j),hi(j),q);
    pick=right(packets(:,1))'+packets(:,2)+1;
    assert(isequal(c(pick)',[4 2 4 2 3 4 2 4 2 6 2 4 3 2 4 2]));
    assert(isequal(find(c==5)'-1,right([5 8 12])+445));
    assert(v(right(1)+1)==lo(j) && v(right(2)+21)==hi(j));
    assert(~any(l(right(3)+1:right(5))) && nnz(b)==7 && nnz(e)==9);
    ds=Simulink.SimulationData.Dataset;
    for k=1:7,ds=ds.addElement(timeseries(d(:,k),t));end
    in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(n-1));
    out=sim(in.setExternalInput(ds)); expected={v,l,e,g,b,c,tick};
    for k=1:7
        s=out.yout.getElement(k).Values;assert(isa(s.Data,'double') && isequal(s.Time,t));
        assert(isequal(s.Data(:),double(expected{k})),'试验 %d 端口 %d 不一致',j,k);
    end
    report.cases=j;report.frames=report.frames+n;
    report.counters(j).origin=origin;report.counters(j).baseSequence=q;
    report.counters(j).accepted=nnz(b);report.counters(j).invalid=nnz(c==3);
    report.counters(j).timeout=nnz(c==5);report.counters(j).rejectedHeader=nnz(c==4);
end
if ~isempty(dest)
    f=fopen(dest,'w');assert(f>=0);done=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end
