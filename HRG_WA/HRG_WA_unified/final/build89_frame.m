function build89_frame()
% 第89号基带时延子实验。只接入原有均衡与 PRL，不接表头和驱动级。
p=params87(0,2);T=p.frame*p.Ts;m='WA89_FrameProbe';
assert(~bdIsLoaded(m),'请先保存并关闭 %s',m);
new_system(m);done=onCleanup(@()close_system(m,0));
set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(T,17),...
    'StopTime',num2str(3400*T,17),'SaveFormat','Dataset','ReturnWorkspaceOutputs','on',...
    'SaveOutput','on','OutputSaveName','yout','SaveTime','off');
w=get_param(m,'ModelWorkspace');
assignin(w,'v87_equal',1);assignin(w,'v87_label',0);assignin(w,'v87_refX',1);assignin(w,'v87_refY',1);
assignin(w,'usePredict89',0);assignin(w,'prlLead',1.75);
g=plant83Graph(m);src={'Ix','Iy','Qx','Qy'};
g.input(src);
for k=1:4
    set_param([m '/' src{k}],'SampleTime',num2str(T,17),'Interpolate','off');
end
g.sub('FrameWindow',@window,p);g.link('FrameWindow',src{:});
z={'FrameWindow/1','FrameWindow/2','FrameWindow/3','FrameWindow/4'};
g.sub('DrivePRL',@start85,p,2);g.link('DrivePRL',z{:});
g.output({'Ix_f','Iy_f','Qx_f','Qy_f','cmdIx','cmdIy','cmdQx','cmdQy','E','S3','az','phi2','lead'},...
    [z {'DrivePRL/1','DrivePRL/2','DrivePRL/3','DrivePRL/4','DrivePRL/5','DrivePRL/6',...
    'DrivePRL/7','DrivePRL/8','DrivePRL/9'}]);
g.finish();set_param(m,'SimulationCommand','update');
save_system(m,fullfile(fileparts(mfilename('fullpath')),[m '.slx']));
end

function window(g,p)
% v87_equal=0 在原路径内直通。启用时两个支路各自执行原始预热。
src={'Ix','Iy','Qx','Qy'};g.input(src);
g.sub('Triangle',@balance87,p);g.link('Triangle',src{:});
p.predict=true;g.sub('Predictor',@balance87,p);g.link('Predictor',src{:});
g.block('Constant','Predict','Value','usePredict89');
out={'selIx','selIy','selQx','selQy'};
for k=1:4
    tag=['/' num2str(k)];
    g.op('Switch',out{k},{['Predictor' tag],'Predict',['Triangle' tag]},'Threshold','.5');
end
g.output({'Ix_f','Iy_f','Qx_f','Qy_f'},out);
end
