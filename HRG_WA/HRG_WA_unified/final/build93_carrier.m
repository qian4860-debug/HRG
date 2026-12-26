function build93_carrier(n)
% #93 M2 scalar carrier. Test stimulus and estimation use separate paths.
root=fileparts(fileparts(mfilename('fullpath')));
[p,~]=case93(n,50,1,0);
src=sprintf('WA92_EF_N%d',n);m=sprintf('WA93_M2_N%d',n);
assert(~bdIsLoaded(src) && ~bdIsLoaded(m));
scratch=tempname;mkdir(scratch);
tmp=fullfile(scratch,[m '.slx']);copyfile(which([src '.slx']),tmp);
load_system(tmp);closeNew=onCleanup(@()close_system(m,0));
ws=get_param(m,'ModelWorkspace');
for k={'ef93','step93','flip93','motion93','track93'},assignin(ws,k{1},0);end
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),'StopTime','2.2',...
    'EnableMultiTasking','off','AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on',...
    'SaveTime','off','SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','#93 M2 phase witnesses, differential pole tracking and gated DAC16 residue');
patch93_carrier(m,p);
set_param(m,'SimulationCommand','update');
save_system(m);clear closeNew
copyfile(tmp,fullfile(root,'final',[m '.slx']));
delete(tmp);rmdir(scratch);rehash;
fprintf('Built %s\n',m);
end
