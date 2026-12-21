function T=transfer85(dest)
% 冻结2秒局部标定，独立更换噪声并改变开机条件。不得用结果回写标定参数。
% 复用总图在不同残余能量、温度下的角速度输出和静止误判。仅在离线记分时读取真值。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,dest=fullfile(root,'tests');end
m='WA85_Nav_TDM_Mux';assert(~bdIsLoaded(m));
load_system(fullfile(root,'final',[m '.slx']));done=onCleanup(@()close_system(m,0));
for k=1:6
    p=carrier85_params();p.omega=0;p.frames=3400;
    switch k
        case 2,p.tempC=25.1;
        case 3,p.tempC=24.9;
        case 4,p.E0=1e-6;p.betaDeg=0;
        case 5,p.E0=1e-6;p.betaDeg=45;
        case 6,p.tempRate=0;
    end
    in=input85(m,p,3);in=in.setModelParameter('SimulationMode','accelerator');
    names={'ThermalX','ThermalY','NoiseX','NoiseY'};
    for j=1:4
        in=in.setBlockParameter([m '/Carrier/Condition/Source' names{j}],'Seed',num2str(89200+j));
    end
    y=sim(in);v=y.yout;angle=double(v{10}.Values.Data(:));t=v{10}.Values.Time(:);idx=t>1;
    assert(numel(angle)==3401 && nnz(idx)==1700);
    a=polyfit(t(idx),angle(idx),1);valid=v{14}.Values.Data(:);direction=v{18}.Values.Data(:);
    r(k)=struct('caseID',k,'E0',p.E0,'betaDeg',p.betaDeg,'initialTemp_C',p.tempC,'slope_C_s',p.tempRate,...
        'estimated_urad_s',a(1)*1e6,'wrongStill',nnz(direction(idx)),'frames',nnz(idx),'angleFrames',nnz(valid(idx))); %#ok<AGROW>
end
T=struct2table(r);writetable(T,fullfile(dest,'transfer85.csv'));disp(T);
end
