function [r,out]=sim85_carrier(p,mode)
% 单工况复验，r 返回每个完整帧上的独立测量和物理见证量。
root=fileparts(fileparts(mfilename('fullpath')));
names={'WA85_Continuous','WA85_TDM_NonMux','WA85_TDM_Mux'};
m=names{mode};
if ~bdIsLoaded(m)
    load_system(fullfile(root,'final',[m '.slx']));c=onCleanup(@()close_system(m,0)); %#ok<NASGU>
end
in=input85(m,p,mode);out=sim(in);r=frames85(out,p.frames);
end
