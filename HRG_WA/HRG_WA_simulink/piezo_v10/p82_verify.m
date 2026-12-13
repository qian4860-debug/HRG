function info=p82_verify(base,rebuild,subset)
% 11 个旧模型的 241 拍原始波形由独立进程 p82_snapshot(old,base) 生成。
% 重建后从磁盘单独装载，每个端口逐一审计，指标从未打包的标量记录离线比对。
% rebuild=false 直接核对当前模型，true 重建后恢复旧工作区系数，2 只恢复系数。
% 仅结构迁移时保留旧的离散化结果，避免重新计算 expm 引入差异。subset 为批处理分组。
root=fileparts(mfilename('fullpath')); prior=path; finish=onCleanup(@()path(prior));
if nargin<2,rebuild=false;end
assert(ismember(rebuild,[0 1 2]));
subs={'','revision_v10_1','revision_v10_2','revision_v10_2_cn','electrical',...
    'quality_dashboard','compensation_research','noise_research'};
for i=1:numel(subs)
    item=fullfile(root,subs{i});addpath(item);
    if isfolder(fullfile(item,'models')),addpath(fullfile(item,'models'));end
end
mnames={'hrg_wa_v10_piezo','hrg_v10_electrical_only','hrg_wa_v10_1_piezo','hrg_wa_v10_1_low_rate',...
    'hrg_wa_v10_2_modular','hrg_wa_v10_2_port_bench','hrg_wa_v10_2_cn_modular',...
    'hrg_wa_v10_2_cn_port_bench','hrg_wa_quality_monitor','hrg_wa_compensation_research','hrg_wa_noise_research'};
subidx=[1 5 2 2 3 3 4 4 6 7 8];
kinds={'p10','e','p101','low','p102','p102','p103','p103','quality','comp','sn'};
if nargin<3,subset=1:11;end
info=struct; info.matlab=version('-release');
for k=subset
    mdl=mnames{k}; fprintf('start %s\n',mdl);ref=load(fullfile(base,[mdl '.mat']));
    p=ref.p;c=ref.c;pp=ref.plant_p; dir1=fullfile(root,subs{subidx(k)});
    if rebuild
        if rebuild==2
            load_system(fullfile(dir1,'models',[mdl '.slx']));
        elseif k==4
            p101_build_low_rate(p);
        else
            p82_carrier(dir1,mdl,p,c,pp,kinds{k},endsWith(mdl,'port_bench'));
        end
        if k~=4
            assert(getSimulinkBlockHandle([mdl '/Piezo_Head_and_Circuits'])>=0);
            mw=get_param(mdl,'ModelWorkspace');
            for key={'Ad','Bd','x0'}
                assignin(mw,key{1},ref.(key{1}));
            end
            p82_spectra(mdl,kinds{k});
            save_system(mdl);
        end
        close_system(mdl,0);
    end
    assert(~bdIsLoaded(mdl));load_system(fullfile(dir1,'models',[mdl '.slx']));
    cleanup=onCleanup(@()close_system(mdl,0));
    r=audit(mdl);
    r.spectra=numel(find_system(mdl,'Regexp','on','Name','^Spectrum_(ADC|DAC|Driver)$'));
    if ~ismember(k,[2 4 6 8]), assert(r.spectra==2);end
    if k==1,assert(numel(find_system(mdl,'BlockType','Scope'))==10);end
    if k~=4
        mw=get_param(mdl,'ModelWorkspace');
        for key={'Ad','Bd','x0'}
            assert(isequal(getVariable(mw,key{1}),ref.(key{1})),[mdl ' ' key{1}]);
        end
        r.frozen_discretization=true;
    end
    o=p82_collect(sim(mdl,'StopTime',ref.stop)); fields=fieldnames(ref.tr);
    r.samples=0; r.values=0; r.errors=struct;
    for j=1:numel(fields)
        key=fields{j}; orig=ref.tr.(key); val=o.get(key); actual=val.Data;
        assert(isequal(size(orig),size(actual)) && isequal(isnan(orig),isnan(actual)),key);
        keep=isfinite(orig);assert(isequal(keep,isfinite(actual)),key);
        absErr=max(abs(orig(keep)-actual(keep)),[],'all');
        scale=max(max(abs(orig),[],1,'omitnan'),1e-15);
        normErr=max(abs(orig-actual)./scale,[],'all','omitnan');
        r.errors.(key)=struct('max_abs',absErr,'normalized',normErr);
        if contains(key,'state')
            r.errors.(key).ok=normErr<1e-7;
        else
            r.errors.(key).ok=absErr<1e-9;
        end
        r.samples=size(actual,1); r.values=r.values+numel(actual);
    end
    assert(r.samples==241); r.passed=all(structfun(@(x)x.ok,r.errors)); info.(mdl)=r; fprintf('checked %s %s\n',mdl,jsonencode(r));
    clear cleanup
end
for k=subset
    assert(info.(mnames{k}).passed,'与旧模型逐拍对比失败 %s',mnames{k});
end
if numel(subset)==11
    target=fullfile(root,'evidence');if ~isfolder(target),mkdir(target);end
    fid=fopen(fullfile(target,'scalar82.json'),'w','n','UTF-8');assert(fid>0);
    writeDone=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(info,'PrettyPrint',true));
end
end

function r=audit(m)
% 链接的物理库、所有可下钻层级均参与检查。以离散状态行和物理控制器接口为界。
allBlocks=find_system(m,'LookUnderMasks','all','FollowLinks','on','Type','Block');
types=get_param(allBlocks,'BlockType');
bad=intersect(types,{'Mux','Demux','BusCreator','BusSelector','Selector','DiscreteStateSpace',...
    'StateSpace','Reshape','BusAssignment','Concatenate','FromWorkspace'});
assert(isempty(bad),'有非标量模块 %s',strjoin(bad,','));
feval(m,[],[],[],'compile'); term=onCleanup(@()feval(m,[],[],[],'term'));
r=struct('blocks',numel(types),'ports',0,'gains',nnz(strcmp(types,'Gain')),...
    'unit_delays',nnz(strcmp(types,'UnitDelay')),'forbidden',0,'non_scalar',0);
for j=1:numel(allBlocks)
    p=allBlocks{j}; w=get_param(p,'CompiledPortWidths');
    widths=[w.Inport(:);w.Outport(:)];r.ports=r.ports+numel(widths);
    assert(all(widths==1),'非标量信号 %s',p);
    if strcmp(types{j},'Gain'),assert(strcmp(get_param(p,'Multiplication'),'Element-wise(K.*u)'));end
    if strcmp(types{j},'Goto'),assert(strcmp(get_param(p,'TagVisibility'),'local'));end
end
end
