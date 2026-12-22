function [p,mode,m,single]=case8788(j,code)
% 序号1–3为双链，4/5为选择同一端接的单链，6/7为相应的投影分支，8为异端双链延迟补偿。
models={'WA87A_Continuous_Swap','WA87A_TDM_NonMux_RoleRev','WA87A_TDM_Mux_Swap',...
    'WA88_NonMux_Shared','WA88_Mux_Shared','WA88_NonMux_Project','WA88_Mux_Project','WA87B_NonMux_Predict'};
map=[1 2 3 2 3 2 3 2];mode=map(j);m=models{j};single=j>=4 && j<=7;
p=params87(code,mode);
if j==8,p.predict=true;elseif j>=6,p.level=2;end
if single,p.role=0;p.cross=0;end
end
