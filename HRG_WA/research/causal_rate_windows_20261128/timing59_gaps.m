function report=timing59_gaps(folder)
% 原生估计器单元台架：逐个撤销量化、发布、导航质量位，再跳过一个候选时间戳。
% 从交付 SLX 复制实际估计子系统，只在台架根输入口施加已知角度；复用其原生 FIR 与发布门。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
model='hrg_causal_rate_native'; source=fullfile(folder,[model '.slx']);
wasLoaded=bdIsLoaded(model); if wasLoaded
    assert(strcmpi(source,get_param(model,'FileName')) && strcmp(get_param(model,'Dirty'),'off'));
else
    load_system(source);
end
clean=onCleanup(@()closeIfOpened(model,wasLoaded)); %#ok<NASGU>
c=getVariable(get_param(model,'ModelWorkspace'),'c'); c.biasWeights=zeros(5,1);
name='hrg_causal_gap_test';assert(~bdIsLoaded(name));new_system(name);
testCleanup=onCleanup(@()close_system(name,0)); %#ok<NASGU>
dt=c.frame*c.Ts; n=2600; clock=(0:n-1)'*dt; t=clock+(c.validEnd+c.adcLatency)*c.Ts;
flagOff=[500 1020 1540]; gap=2060; t(gap:end)=t(gap:end)+dt; angle=.3e-3*t;
inrow=zeros(n,10);inrow(:,1)=t;inrow(:,9)=angle;inrow(:,[7 8 10])=1;
flags=[7 8 10]; for j=1:3,inrow(flagOff(j),flags(j))=0;end
set_param(name,'Solver','FixedStepDiscrete','FixedStep',num2str(dt,17),'StopTime',num2str(clock(end),17), ...
    'SaveTime','off','ReturnWorkspaceOutputs','on');
assignin(get_param(name,'ModelWorkspace'),'c',c);
add_block('simulink/Ports & Subsystems/In1',[name '/Candidate rows'],'PortDimensions','10','SampleTime',num2str(dt,17));
add_block([model '/Three angle observations/Candidate records/Causal angular rate'],[name '/Estimator']);
add_line(name,'Candidate rows/1','Estimator/1');
stim=Simulink.SimulationData.Dataset;stim=stim.addElement(timeseries(inrow,clock),'Candidate rows');
in=Simulink.SimulationInput(name);in=in.setExternalInput(stim);o=sim(in);score=o.causalScore;
assert(isequal(size(score),[n 6]) && max(abs(t-score(:,1)))<1e-12);
ok=all(inrow(:,[7 8 10])==1,2);[ref,ready]=timing59_rates(t,angle,ok,dt);
nr=score(:,[3 5]);assert(isequal(ready,logical(score(:,[4 6]))) && isequal(isnan(nr),~ready));
delta=max(abs(nr(ready)-ref(ready)));assert(delta<1e-7 && max(abs(nr(ready)-.3))<1e-7);
for j=1:2
    count=c.windowFrames(j); assert(find(ready(:,j),1)==count);
    for ix=flagOff
        assert(ready(ix-1,j) && ~any(ready(ix:ix+count-1,j)) && ready(ix+count,j));
    end
    assert(ready(gap-1,j) && ~any(ready(gap:gap+count-2,j)) && ready(gap+count-1,j));
end
report=struct('fixture_frames',n,'withdrawn_columns',flags,'invalid_frame_indices',flagOff, ...
    'timestamp_gap_index',gap,'window_frames',c.windowFrames,'initial_ready_indices',c.windowFrames, ...
    'invalid_recovery_frame_indices',flagOff(:)+c.windowFrames,'gap_recovery_frame_indices',gap-1+c.windowFrames, ...
    'reference_rate_mrad_s',.3,'native_matlab_max_delta_mrad_s',delta);
fid=fopen(fullfile(folder,'timing59_gaps.json'),'w','n','UTF-8'); assert(fid>=0);
guard=onCleanup(@()fclose(fid)); %#ok<NASGU>
fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end

function closeIfOpened(model,wasLoaded)
if ~wasLoaded && bdIsLoaded(model),close_system(model,0);end
end
