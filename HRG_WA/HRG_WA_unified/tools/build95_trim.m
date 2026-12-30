function build95_trim
% 在 ADC 后及 DAC 前加标量逆补偿，单独保存对照模型。
% Frozen B remains untouched. Add measured inverse coefficients as a control.
root=fileparts(fileparts(mfilename('fullpath')));m='WA95_CalCIC_M2_N200';
assert(~bdIsLoaded(m));scratch=tempname;mkdir(scratch);tmp=fullfile(scratch,[m '.slx']);
copyfile(which('WA95_MypipeCIC_M2_N200.slx'),tmp);load_system(tmp);
cleanup=onCleanup(@()close_system(m,0));ws=get_param(m,'ModelWorkspace');
a=cal95_pipe(2217);for key=fieldnames(a)',assignin(ws,key{1},a.(key{1}));end
for id='AB'
    g=plant83Graph([m '/Acquisition/ADC' id]);delete_line(g.s,'ToVolts/1','CIC5/1');
    g.sub('Post',@trim,true);g.link('Post','ToVolts');g.wire('Post','CIC5');g.finish();
end
for id='xy'
    g=plant83Graph([m '/Drive/DAC' id]);delete_line(g.s,'command_V/1','LSBraw/1');
    g.sub('Pre',@trim,false);g.link('Pre','command_V');g.wire('Pre','LSBraw');g.finish();
end
set_param(m,'Description','#95 B supplementary inverse fixture. Not a substitute for the frozen untrimmed case.');
set_param(m,'SimulationCommand','update');save_system(m);clear cleanup
copyfile(tmp,fullfile(root,'final',[m '.slx']));delete(tmp);rmdir(scratch);rehash;
end
function trim(g,adc)
g.input({'V'});scale=2;k='p95_pre';if adc,scale=1;k='p95_trim3';end
g.gain('Scaled','V',scale);g.op('Saturate','x',{'Scaled'},'LowerLimit','-1','UpperLimit','1');
g.prod('x2','x','x');g.prod('x3','x2','x');g.gain('A','x3',4);g.gain('B','x',3);
g.sum('T3','+-','A','B');gain(g,'Err3','T3',k);
if adc
    g.prod('x5','x2','x3');g.gain('P','x5',16);g.gain('M','x3',20);g.gain('L','x',5);
    g.sum('T5','+-+','P','M','L');gain(g,'Err5','T5','p95_trim5');
    g.sum('Err','++','Err3','Err5');
else
    g.gain('Err','Err3',1);
end
g.gain('Q24','Err',2^24);g.op('Rounding','Code',{'Q24'},'Operator','round');
g.gain('delta','Code',2^-24);g.sum('New','++','V','delta');g.output({'Y'},{'New'});
end
function gain(g,n,x,k)
g.op('Gain',n,{x},'Gain',k,'Multiplication','Element-wise(K.*u)');
end
