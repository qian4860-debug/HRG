function build86b_triwitness()
% 生成第86B号独立三源正交旁证与共同污染检测原生子图 WA86B_TriWitness.slx。
here=fileparts(mfilename('fullpath'));
m='WA86B_TriWitness';
assert(~bdIsLoaded(m),'请先关闭 %s',m);
new_system(m);shut=onCleanup(@()close_system(m,0)); %#ok<NASGU>
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','StopTime','20399',...
    'LoadExternalInput','off','SaveOutput','on','OutputSaveName','yout',...
    'SaveFormat','Dataset','ReturnWorkspaceOutputs','on',...
    'Description','第86B号三源正交动态共模上界与C+W共同污染检测原生模型(10标量入/6标量出)。');
g=plant83Graph(m);
bound86b_graph(g,1);
g.finish();
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(here,[m '.slx']));
fprintf('Built %s.slx\n',m);
end
