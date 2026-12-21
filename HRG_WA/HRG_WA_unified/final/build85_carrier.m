function build85_carrier(select,p)
% 生成三种原生载波闭环及可独立打开的直通、起振子图。模型保存全部标量参数。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,select=1:5;end
if nargin<2,p=carrier85_params();end
names={'WA85_Continuous','WA85_TDM_NonMux','WA85_TDM_Mux','TDM_Sideband_FC','ColdStartup_DEF12'};
load_system('simulink');
for j=select
    m=names{j};assert(~bdIsLoaded(m));new_system(m);c=onCleanup(@()close_system(m,0));t=p.Ts;
    set_param(m,'SolverType','Fixed-step','Solver','FixedStepDiscrete','FixedStep',num2str(t,17),...
        'StopTime',num2str(p.frames*p.frame*p.Ts,17),'EnableMultiTasking','off',...
        'AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on','SaveTime','off',...
        'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
    ws=get_param(m,'ModelWorkspace');a=names85(p);
    for k=fieldnames(a)',assignin(ws,k{1},a.(k{1}));end
    g=plant83Graph(m);folder='final';
    switch j
        case 4
            folder='sense';loop85(g,p,4);g.finish();
        case 5
            folder='drive';loop85(g,p,5);g.finish();
        otherwise
            loop85(g,p,j);layout85(m);
    end
    set_param(m,'SimulationCommand','update');save_system(m,fullfile(root,folder,[m '.slx']));
    fprintf('Built %s\n',m);clear c
end
end

function layout85(m)
% 正向观测链居上，能量/正交控制器与双轴DAC在下方回接。右侧单独读出标量。
place('Timing',38,20,192,310,'right');place('Condition',38,410,192,220,'right');
place('Piezo5E',658,292,218,336,'right');place('Acquisition',1032,208,212,308,'right');
place('Demod',1440,120,193,320,'right');place('Witness',1032,594,208,160,'right');
place('ColdStartup_PRL',1450,829,223,306,'left');place('Drive',630,832,216,236,'left');
out=find_system(m,'SearchDepth',1,'BlockType','Outport');
for i=1:numel(out)
    h=get_param(out{i},'PortHandles');l=get_param(h.Inport,'Line');src=get_param(l,'SrcPortHandle');
    pos=get_param(src,'Position');n=get_param(out{i},'Name');col=get_param(src,'Parent');
    if endsWith(col,'ColdStartup_PRL'),d=-1;o='left';else,d=1;o='right';end
    place(n,pos(1)+d*111-18,pos(2)-7,36,14,o);
end
Simulink.BlockDiagram.routeLine(find_system(m,'SearchDepth',1,'FindAll','on','Type','Line'));
set_param(m,'ZoomFactor','FitSystem');
    function place(n,x,y,w,d,o)
        set_param([m '/' n],'Orientation',o,'Position',[x y x+w y+d]);
    end
end
