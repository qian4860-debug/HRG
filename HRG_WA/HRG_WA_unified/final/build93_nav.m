function build93_nav(n)
% Reuse the verified #92 scalar guard and two sets of calibrated profiles.
root=fileparts(fileparts(mfilename('fullpath')));
[p,~]=case93(n,50,1,0);
src=sprintf('WA92_NavEF_N%d',n);m=sprintf('WA93_Nav_N%d',n);
assert(~bdIsLoaded(src) && ~bdIsLoaded(m));
scratch=tempname;mkdir(scratch);
tmp=fullfile(scratch,[m '.slx']);copyfile(which([src '.slx']),tmp);
load_system(tmp);closeNew=onCleanup(@()close_system(m,0));
ws=get_param(m,'ModelWorkspace');
for k={'ef93','step93','flip93','motion93','track93'},assignin(ws,k{1},0);end
set_param(m,'Description','#93 M2 phase witnesses, DAC residue, direction release and guard');
patch93_carrier([m '/Carrier'],p);
g=plant83Graph(m);g.sizeports('Carrier');
names={'probeIA','probeQA','probeIB','probeQB'};
out={'fitA','fitB','phaseDelta','pairOK'};
for k=1:4
    g.block('Inport',names{k},'Port',num2str(k),'PortDimensions','1',...
        'SampleTime',num2str(p.Ts*p.frame,17),'Interpolate','off');
    g.wire(names{k},'Carrier',k);
    g.block('Outport',out{k},'Port',num2str(68+k),'PortDimensions','1');
    g.wire(['Carrier/' num2str(30+k)],out{k});
end
sources={'Guard/4','Guard/5','Guard/2','Guard/7','Guard/27'};
targets={'motion','motionValid','slow'};
for k=1:5,delete_line(m,sources{k},['Motion92/' num2str(k)]);end
for k=1:3,delete_line(m,['Motion92/' num2str(k)],[targets{k} '/1']);end
delete_block([m '/Motion92']);
g.sub('Motion93',@direction93_graph);g.link('Motion93',sources{:});
for k=1:3,g.wire(['Motion93/' num2str(k)],targets{k});end
g.finish();
set_param(m,'SimulationCommand','update');
save_system(m);clear closeNew
copyfile(tmp,fullfile(root,'final',[m '.slx']));
delete(tmp);rmdir(scratch);rehash;
fprintf('Built %s\n',m);
end
