function build95_fixed_nav()
% 复制第 94 号整机，替换十处数字子系统并复核各标量支线。
% #95-A scalar fixed-point islands in the #94 closed-loop plant.
% Preserve the physical solver, calibration protocol, navigation guard and 76 ports.
root=fileparts(fileparts(mfilename('fullpath')));
p=case93(200,50,1,0);
m='WA95_Fixed_Nav_N200';assert(~bdIsLoaded(m)); load_system('simulink');
scratch=tempname;mkdir(scratch);tmp=fullfile(scratch,[m '.slx']);
copyfile(which('WA94_Nav_N200.slx'),tmp);load_system(tmp);guard=onCleanup(@()close_system(m,0));
set_param(m,'Description','#95-A fixed-point pilot, direction, controller, equalization, AP, Hann and noise-shaping DAC inside #94 plant. External calibration and navigation retain double.');
c=[m '/Carrier'];
% Deleting subsystem contents also deletes the parent's signal stubs.
% Save the actual fan-out of every touched output, not just one branch.
targets={[m '/Motion94'],[c '/ThermalEQ/MainPilot94'],[c '/MainPilotDemod'],[c '/ColdStartup_PRL'],...
    [c '/Drive/DACx'],[c '/Drive/DACy'],[c '/Acquisition/EqualizeA'],[c '/Acquisition/EqualizeB'],...
    [c '/Acquisition/AllPassA'],[c '/Acquisition/AllPassB']};
links=detach95(targets);
clone([m '/Motion94'],'WA95_Fixed_Direction');
clone([c '/ThermalEQ/MainPilot94'],'WA95_Fixed_MainPilot');
for id='xy'
    name=[c '/Drive/DAC' id];
    replace(name,@fixed95_dac_graph,p,false);
end
for id='AB'
    replace([c '/Acquisition/Equalize' id],@fixed95_filter_graph,p,false);
    replace([c '/Acquisition/AllPass' id],@fixed95_filter_graph,p,true);
end
replace([c '/MainPilotDemod'],@fixed95_hann_graph,p);
fprintf('Installed pilot, direction, DAC, filter, allpass and Hann\n');
fixed95_control(m,p);
restore95(links,targets);
fprintf('Installed controller\n');
set_param(m,'SimulationCommand','update');
assert(numel(find_system(m,'SearchDepth',1,'BlockType','Outport'))==76);
save_system(m);clear guard
copyfile(tmp,fullfile(root,'final',[m '.slx']));delete(tmp);rmdir(scratch);rehash
fprintf('Built %s.slx\n',m);
end
function clone(dst,src)
assert(~bdIsLoaded(src));load_system(which([src '.slx']));c=onCleanup(@()close_system(src,0));
Simulink.SubSystem.deleteContents(dst);
Simulink.BlockDiagram.copyContentsToSubSystem(src,dst);
set_param(dst,'ZoomFactor','FitSystem');
end
function replace(s,fn,varargin)
Simulink.SubSystem.deleteContents(s);g=plant83Graph(s);fn(g,varargin{:});g.finish();
end

function links=detach95(targets)
links={};roots=[];
for k=1:numel(targets)
    p=get_param(targets{k},'PortHandles');
    for port=[p.Inport(:);p.Outport(:)]'
        h=get_param(port,'Line');assert(h~=-1,targets{k});
        while get_param(h,'LineParent')~=-1,h=get_param(h,'LineParent');end
        if any(roots==h),continue,end
        roots(end+1)=h; %#ok<AGROW>
        src=get_param(h,'SrcPortHandle');dst=get_param(h,'DstPortHandle');assert(all(dst~=-1));
        a=get_param(src,'Parent');s=get_param(a,'Parent');i=get_param(src,'PortNumber');
        for d=dst(:)'
            b=get_param(d,'Parent');j=get_param(d,'PortNumber');
            links(end+1,:)={s,a,i,b,j}; %#ok<AGROW>
        end
    end
end
for h=roots,delete_line(h);end
end
function restore95(links,targets)
for k=1:size(links,1)
    [s,a,i,b,j]=links{k,:};
    p=get_param(a,'PortHandles');q=get_param(b,'PortHandles');
    add_line(s,p.Outport(i),q.Inport(j),'autorouting','on');
end
for k=1:size(links,1)
    [~,a,i,b,j]=links{k,:};p=get_param(a,'PortHandles');q=get_param(b,'PortHandles');
    line=get_param(p.Outport(i),'Line');assert(ismember(q.Inport(j),get_param(line,'DstPortHandle')));
end
for k=1:numel(targets)
    p=get_param(targets{k},'LineHandles');assert(all([p.Inport(:);p.Outport(:)]>0),targets{k});
end
fprintf('Restored and checked %d scalar destinations across %d subsystems.\n',size(links,1),numel(targets));
end
