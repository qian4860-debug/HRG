function report=waParamSweep85(cache,useParallel,modes)
% 第85号载波闭环扫参。模式按模型分组，模型内每个试验独立起振，按组运行 parsim。
% 保留临时整帧读数供复核，禁止将缓存当作正式模型的输入。噪声各工况同种子。
if nargin<1,cache=fullfile(tempdir,'WA85_native');end
if nargin<2,useParallel=true;end
if nargin<3,modes=1:3;end
if ~isfolder(cache),mkdir(cache);end
root=fileparts(fileparts(mfilename('fullpath')));
names={'WA85_Continuous','WA85_TDM_NonMux','WA85_TDM_Mux'};
report=struct('parallel',logical(useParallel),'release',version('-release'),'workers',0);
if useParallel
    pool=gcp('nocreate');
    if isempty(pool),pool=parpool('Processes',2);end
    report.workers=pool.NumWorkers;
end
for mode=modes
    m=names{mode};assert(~bdIsLoaded(m));
    load_system(fullfile(root,'final',[m '.slx']));finish=onCleanup(@()close_system(m,0));
    clear inputs results allp
    for j=1:12
        p=carrier85_params();
        if j<=9
            p.arm=mod(j-1,3);p.cc=floor((j-1)/3)*1e-12;
        else
            p.omega=(j-11)*1e-5;p.frames=3400;
        end
        allp(j)=p; %#ok<AGROW>
        in=input85(m,p,mode);
        inputs(j)=in.setModelParameter('SimulationMode','accelerator'); %#ok<AGROW>
    end
    tic
    if useParallel
        results=parsim(inputs,'ShowProgress','on','StopOnError','on','ManageDependencies','off','TransferBaseWorkspaceVariables','off');
    else
        for j=1:numel(inputs),results(j)=sim(inputs(j));end %#ok<AGROW>
    end
    for j=1:numel(results)
        p=allp(j);out=results(j);assert(isempty(out.ErrorMessage),out.ErrorMessage);
        r=frames85(out,p.frames);
        save(fullfile(cache,sprintf('m%d_case%02d.mat',mode,j)),'p','r','mode','j','report');
        fprintf('mode %d case %d frames %d E %.7f clips %d\n',mode,j,p.frames,r.E(end),sum(r.clips));
    end
    toc;clear finish
end
end
