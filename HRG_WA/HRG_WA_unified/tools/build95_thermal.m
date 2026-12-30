function build95_thermal
% 将定点导航与非理想转换器连接，保留整机七十六个标量端口。
% Combine A and B without modifying either baseline.
root=fileparts(fileparts(mfilename('fullpath')));m='WA95_FixedCIC_Nav_N200';
assert(~bdIsLoaded(m));scratch=tempname;mkdir(scratch);tmp=fullfile(scratch,[m '.slx']);
copyfile(which('WA95_Fixed_Nav_N200.slx'),tmp);load_system(tmp);
cleanup=onCleanup(@()close_system(m,0));patch95_pipe(m,[m '/Carrier']);
set_param(m,'Description','#95 D. Fixed Nav + 2217 behavioral chain and DAC14. Use run95_thermal.');
set_param(m,'SimulationCommand','update');save_system(m);clear cleanup
copyfile(tmp,fullfile(root,'final',[m '.slx']));delete(tmp);rmdir(scratch);rehash;
end
