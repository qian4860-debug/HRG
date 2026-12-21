function results=gain85(dest,root)
% 第85号驱动级余量复核。改变增益时同时重算表头、电气副本和控制器的力到电压换算。
% 不改动已存原生图，不重用机械状态。噪声种子、2 pF 直通与检测窗均按主扫参第9组。
if nargin<2,root=fileparts(fileparts(mfilename('fullpath')));end
if nargin<1,dest=fullfile(root,'tests');end
baseline=readtable(fullfile(root,'tests','carrier85_cases.csv'));
models={'WA85_Continuous','WA85_TDM_NonMux','WA85_TDM_Mux'};
p0=carrier85_params();assert(p0.driveGain==40 && p0.arm==2);
k=0;
for mode=1:3
    m=models{mode};assert(~bdIsLoaded(m));
    load_system(fullfile(root,'final',[m '.slx']));done=onCleanup(@()close_system(m,0));
    for factor=[40 20]
        p=p0;p.driveGain=factor;
        in=input85(m,p,mode);in=in.setModelParameter('SimulationMode','accelerator');
        for q={'Ix','Iy','Qx','Qy'}
            b=[m '/ColdStartup_PRL/Drive' q{1}];
            g=str2double(get_param(b,'Gain'));assert(isfinite(g) && g<0);
            in=in.setBlockParameter(b,'Gain',num2str(g*p0.driveGain/factor,17));
        end
        y=frames85(sim(in),p.frames);
        amp=sqrt(y.x.^2+y.y.^2+y.vx.^2+y.vy.^2);
        last=find(abs(amp-1)>.05,1,'last');if isempty(last),last=0;end
        ms=(last+1)/1.7;if last+1>p.frames-85,ms=NaN;end
        if factor==40
            ref=baseline(baseline.mode==mode & baseline.run==9,:);
            assert(height(ref)==1 && abs(ref.finalA-amp(end))<1e-10 && abs(ms-ref.startup_ms)<1e-8);
        end
        k=k+1;
        rows(k)=struct('mode',mode,'driveGain',factor,'startup_ms',ms,'under300',ms<300,...
            'physicalA300ms',amp(510),'physicalA500ms',amp(end),'adcClips',sum(y.clips)); %#ok<AGROW>
    end
    clear done
end
results=struct2table(rows);disp(results);writetable(results,fullfile(dest,'gain85.csv'));
end
