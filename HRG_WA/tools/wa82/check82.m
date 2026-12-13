function check82(oldroot,newroot,output,indices)
% 按清单独立载入每个旧、新磁盘模型，逐端口核验后做相同输入的短仿真回归。
% 此处只评价数值迁移，不沿用历史长期性能验收结论。
list=readlines(fullfile(fileparts(mfilename('fullpath')),'models82.lst'),'EmptyLineRule','skip');
if nargin<4,indices=1:numel(list);end
if ~isfolder(output),mkdir(output);end
for k=indices
    rel=char(list(k)); [~,m]=fileparts(rel);
    fprintf('CHECK %d %s\n',k,m);
    try
        [~,a]=drive(fullfile(oldroot,rel),m,false);
        [record,b]=drive(fullfile(newroot,rel),m,true);
        record.model=rel;record.release=version('-release');record.samples=0;
        record.checked={}; record.peak_abs=0; record.normalized=0;
        names=fieldnames(a);
        for j=1:numel(names)
            key=names{j}; x=a.(key);y=b.(key);
            assert(isequal(size(x),size(y)),'维度改变 %s %s %s',key,mat2str(size(x)),mat2str(size(y)));
            assert(isequal(isfinite(x),isfinite(y)),'有限性改变');
            if isempty(x),continue;end
            record.samples=record.samples+numel(x);record.checked{end+1}=key;
            delta=abs(x-y);
            record.peak_abs=max(record.peak_abs,max(delta,[],'all'));
            record.normalized=max(record.normalized,max(delta./max(1,abs(x)),[],'all'));
        end
        assert(record.samples>0,'缺少有效比较数据');
        record.passed=record.normalized<1e-7;
        fid=fopen(fullfile(output,[m '.json']),'w','n','UTF-8');fprintf(fid,'%s\n',jsonencode(record));fclose(fid);
        fprintf('CHECK OK %d %.4g %d\n',record.samples,record.normalized,record.passed);
    catch err
        report=getReport(err,'extended','hyperlinks','off');disp(report);
        fid=fopen(fullfile(output,[m '.error']),'w','n','UTF-8');fprintf(fid,'%s',report);fclose(fid);
    end
end
end

function [r,y]=drive(file,m,check)
assert(~bdIsLoaded(m));
load_system(file);cleanup=onCleanup(@()close_system(m,0));
bl=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
types=get_param(bl,'BlockType'); r.blocks=numel(bl);r.ports=0;
if check
    bad=ismember(types,{'Mux','Demux','Reshape','Selector','BusCreator','BusSelector','Concatenate','BusAssignment','S-Function','M-S-Function','MATLABFcn','MATLABSystem'});
    assert(~any(bad),'发现不允许的模块');
    feval(m,[],[],[],'compile');release=onCleanup(@()feval(m,[],[],[],'term'));
    widths=get_param(bl,'CompiledPortWidths');
    for i=1:numel(bl)
        w=widths{i}; p=[w.Inport(:);w.Outport(:)];
        assert(all(p==1),'非标量 %s %s',bl{i},mat2str(p));
        r.ports=r.ports+numel(p);
    end
    clear release
end
in=Simulink.SimulationInput(m);
step=get_param(m,'FixedStep');
switch step
    case 'c.Ts',finish='min(c.duration,3*c.frame*c.Ts)';
    case 'L.T',finish='min(c.duration-L.T,8*L.T)';
    case 'Ts',finish='min(numel(driveOn)-1,3199)*Ts';
    case 'frameDt',finish='(size(replayData,1)-1)*frameDt';
    otherwise,finish='2047';
end
in=in.setModelParameter('StopTime',finish);
if strcmp(step,'1')
    t=(0:2047)'; z=0.002*sin(t/35);
    if contains(m,'drive72'),v=[t z -3*z];
    elseif contains(m,'split73'),v=[0.5+z z];
    elseif contains(m,'split74'),v=[0.5+z z 0*t 50+z ones(size(t))];
    else,v=[0.5+z z 0*t 50+z ones(size(t)) -0.01*z];end
    in=in.setExternalInput([t v]);
end
o=sim(in);
if check,o=wa82_collect(o);end
y=struct();
for s=reshape(o.who,1,[])
    key=s{1};
    if ~isempty(regexp(key,'__\d\d$','once')) || strcmp(key,'tout'),continue;end
    a=o.get(key);
    if isnumeric(a)||islogical(a),y.(key)=double(a);end
    if isa(a,'Simulink.SimulationData.Dataset')
        keys=a.getElementNames();
        for i=1:numel(keys)
            tag=keys{i};
            if isempty(tag)||~isempty(regexp(tag,'__\d\d$','once')),continue;end
            v=a.getElement(tag).Values;
            if isempty(v.Time),continue;end
            x=v.Data;
            if ~v.IsTimeFirst,x=permute(x,[ndims(x) 1:ndims(x)-1]);end
            y.(['SDI_' tag])=double(reshape(x,numel(v.Time),[]));
        end
    end
end
end
