function build95_aaf()
% 创建两轴标量导频相位预扣模块并接入双音反演。
% Two independent scalar phase derotators per channel. No gain inversion.
root=fileparts(fileparts(mfilename('fullpath')));
p=case92(200,50,50);
m='WA95_AAF_Pilot'; assert(~bdIsLoaded(m)); load_system('simulink');
new_system(m); guard=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/1700,17),...
    'StopTime','1','EnableMultiTasking','off','ReturnWorkspaceOutputs','on',...
    'AlgebraicLoopMsg','error','SaveTime','off','SaveOutput','on',...
    'SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','95-C | Butterworth phase correction before 5f0/9f0 inversion. Set aafFc_Hz to the design corner only.');
ws=get_param(m,'ModelWorkspace'); assignin(ws,'aafFc_Hz',200000);
g=plant83Graph(m);
names={'IA1','QA1','IA2','QA2','IB1','QB1','IB2','QB2','T_hat','enabled'};
g.input(names);
for k=1:numel(names)
    set_param([m '/' names{k}],'SampleTime',num2str(1/1700,17),'Interpolate','off');
end
src=names;
for k=1:2:7
    id=names{k}(2:3); h=5+4*(id(2)=='2'); n=['Correct' id];
    g.sub(n,@rotator,h*p.f0); g.link(n,names{k},names{k+1});
    src{k}=[n '/1']; src{k+1}=[n '/2'];
end
g.sub('DualToneObserver',@track94_mainpilot_graph,p);
g.link('DualToneObserver',src{:});
out=arrayfun(@(i)sprintf('DualToneObserver/%d',i),1:8,'UniformOutput',false);
g.output({'fcA_Hz','fcB_Hz','diff_mrad','tauA_ns','tauB_ns','isValid','delayAlarm','fastMode'},out);
g.finish(); set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
end

function rotator(g,f)
g.input({'rawI','rawQ'});
x=sprintf('(%d/aafFc_Hz)',f);
arg=['atan2(sqrt(2)*' x ',1-' x '^2)'];
for id='IQ'
    g.op('Gain',[id 'c'],{['raw' id]},'Gain',['cos(' arg ')'],'Multiplication','Element-wise(K.*u)');
    g.op('Gain',[id 's'],{['raw' id]},'Gain',['sin(' arg ')'],'Multiplication','Element-wise(K.*u)');
end
g.sum('Iout','+-','Ic','Qs'); g.sum('Qout','++','Is','Qc');
g.output({'I','Q'},{'Iout','Qout'});
end
