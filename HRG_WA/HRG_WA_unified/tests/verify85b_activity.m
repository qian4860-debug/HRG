function T=verify85b_activity(dest)
% 直接复制已发布整机内的健康子图，不重建判决器。每组从零启动，25包。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
src='WA85B_Nav_TDM_Mux';m='Check85bThermalActivity';fs=1700;
assert(~bdIsLoaded(src) && ~bdIsLoaded(m));
load_system(src);a=onCleanup(@()close_system(src,0));new_system(m);b=onCleanup(@()close_system(m,0));
add_block([src '/Guard/Health'],[m '/Health']);
set_param(m,'Solver','FixedStepDiscrete','FixedStep',num2str(1/fs,17),'ReturnWorkspaceOutputs','on',...
    'SaveOutput','on','SaveFormat','Dataset','OutputSaveName','yout');
for j=1:8
    k=num2str(j);add_block('built-in/Inport',[m '/x' k],'Port',k,'PortDimensions','1','Interpolate','off','SampleTime',num2str(1/fs,17));
    add_line(m,['x' k '/1'],['Health/' k]);
end
for j=1:2
    k=num2str(j);add_block('built-in/Outport',[m '/z' k],'Port',k);add_line(m,['Health/' k],['z' k '/1']);
end
n=(0:25*425-1)';stamp=n/fs;packet=double(mod(n,425)==212);u=cumsum(packet);
tag={'flat','heating','cooling','alternating','fastRamp','badCount','badReply','lockLoss','slowCommonRamp','noPilot','pilotLost'};
for j=1:numel(tag)
    cmd=pilot86cm_code(packet);cm=200-2.125*u;count=n;cv=ones(size(n));delta=zeros(size(n));
    switch j
        case 1,cm(:)=200;
        case 3,cm=200+2.125*u;
        case 4,cm=200+.2*(-1).^u;
        case 5,cm=200+4.2*u;
        case 6,count(u>=7)=0;
        case 7,delta(u>=7)=.01;
        case 8,cv(u>=7)=0;
        case 9,cm=200+.15*u;
        case 10,count(:)=-1;cmd(:)=0;
    end
    resp=cm+cmd+delta;
    if j==10,resp(:)=0;end
    if j==11,count(u>=7)=-1;cmd(u>=7)=0;resp(u>=7)=0;end
    vals={cm,cv,n,packet,n,count,cmd,resp};[ok,reason,old]=health85b(vals{:});
    ds=Simulink.SimulationData.Dataset;time=stamp;time(2:end)=time(2:end)-.25/fs;
    for k=1:8,ds=ds.addElement(timeseries([vals{k};vals{k}(end)],[time;stamp(end)+.25/fs]));end
    in=Simulink.SimulationInput(m);in=in.setModelParameter('StopTime',num2str(stamp(end),17));
    z=sim(in.setExternalInput(ds));v=z.yout;
    diff=nnz(double(v{1}.Values.Data(:))~=ok)+nnz(double(v{2}.Values.Data(:))~=reason);
    stats(j)=struct('scenario',tag{j},'frames',numel(n),'packets',nnz(packet),'oldTrips',nnz(old),...
        'newTrips',nnz(reason),'lastCode',reason(find(packet,1,'last')),'differences',diff); %#ok<AGROW>
end
T=struct2table(stats);disp(T)
assert(all(T.differences==0) && all(T.newTrips(1:3)==0) && isequal(T.lastCode(4:11)',[6 6 7 9 1 0 6 7]));
writetable(T,fullfile(dest,'activity85b.csv'));
end
