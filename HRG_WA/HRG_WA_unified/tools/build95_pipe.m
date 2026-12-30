function build95_pipe
% 复制原载波模型并替换双 ADC 及双 DAC 的非理想环节。
% #95-B. Only the new copy changes. Two ADC paths and two DAC paths.
root=fileparts(fileparts(mfilename('fullpath')));
m='WA95_MypipeCIC_M2_N200';assert(~bdIsLoaded(m));
scratch=tempname;mkdir(scratch);tmp=fullfile(scratch,[m '.slx']);
copyfile(which('WA94_M2_N200.slx'),tmp);
load_system(tmp);cleanup=onCleanup(@()close_system(m,0));
patch95_pipe(m,m);
set_param(m,'Description','#95 B. M2 differential pilot. ZOH CIC5 + fast wake mask + one-tick equalizer, residual DAC. Use input95_pipe.');
set_param(m,'SimulationCommand','update');save_system(m);clear cleanup
copyfile(tmp,fullfile(root,'final',[m '.slx']));delete(tmp);rmdir(scratch);rehash;
end
