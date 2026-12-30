function build95_af1g()
% 以连续双链表头重建 Mode 1，在两个 ADC 位置切换四位调制及 PCM 对照。
% Rebuild a fresh Mode 1 #91 carrier, then replace both ADCs in memory.
root=fileparts(fileparts(mfilename('fullpath')));
[p,m]=case95_af1g(); mode=1; assert(~bdIsLoaded(m)); load_system('simulink');
new_system(m); closeModel=onCleanup(@()close_system(m,0));
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(p.Ts,17),...
    'StopTime',num2str(p.frames*p.frame*p.Ts,17),'EnableMultiTasking','off',...
    'AlgebraicLoopMsg','error','ReturnWorkspaceOutputs','on','SaveTime','off',...
    'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout',...
    'Description','95-C | Continuous dual-channel piezo carrier. AF1G 4-bit decoded EF2 model or #94 post-CIC PCM surrogate. No measured silicon claim.');
ws=get_param(m,'ModelWorkspace');
for s={names91(p),coeff90(p,mode,'X'),coeff90(p,mode,'Y'),fc85_coeffs(p,mode)}
    a=s{1}; for f=fieldnames(a)',assignin(ws,f{1},a.(f{1}));end
end
assignin(ws,'af1g95_enabled',1); assignin(ws,'af1g95_pcmScale',2^19);
g=plant83Graph(m); loop91(g,p,mode);
acq=plant83Graph([m '/Acquisition']);
for j=1:2
    id=char('A'+j-1); xy=char('X'+j-1); n=['ADC' id];
    delete_line(acq.s,['Piezo_CV_AFE' id '/1'],[n '/1']);
    delete_line(acq.s,['noise' xy '/1'],[n '/2']);
    delete_line(acq.s,[n '/1'],['Skew' id '/1']);
    delete_line(acq.s,[n '/2'],['clip' xy '/1']);
    delete_block([acq.s '/' n]);
    acq.sub(n,@af1g95_graph,p); acq.link(n,['Piezo_CV_AFE' id],['noise' xy]);
    acq.wire([n '/1'],['Skew' id]); acq.wire([n '/2'],['clip' xy]);
end
% Demod uses the deterministic latency only, no in-run fitting.
lag=[m '/Timing/lagBase'];
set_param(lag,'Value',[get_param(lag,'Value') '+13*(2*pi/200)*af1g95_enabled']);
acq.finish(); g.finish();
set_param(m,'SimulationCommand','update');
save_system(m,fullfile(root,'final',[m '.slx']));
end
