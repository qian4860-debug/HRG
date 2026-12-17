function r=verify84b_direction(file)
% 第84号方向子图独立对照，采用可重复人工信号，核对 425 帧计时、正负方向、失锁与重新填充。
here=fileparts(mfilename('fullpath'));root=fileparts(here);
if nargin<1,file=fullfile(here,'direction84b_native.json');end
old=path;restore=onCleanup(@()path(old)); %#ok<NASGU>
addpath(fullfile(root,'readout'));m='WA84b_direction_check';assert(~bdIsLoaded(m));
new_system(m);clean=onCleanup(@()close_system(m,0)); %#ok<NASGU>
set_param(m,'Solver','FixedStepDiscrete','FixedStep','1','SaveOutput','on','OutputSaveName','yout',...
    'SaveFormat','Dataset','ReturnWorkspaceOutputs','on','StopTime','20399');
add_block('built-in/Subsystem',[m '/Direction']);build84b_direction([m '/Direction']);
t=(0:20399)';d=sign(sin(2*pi*(t+1)/3000));d(mod(t,11)==0)=0;
event=ismember(t,[1200 2021 2375 3279 6100 10240 13000]);c=double(event);c(t==1200)=-1;c(t==6100)=0;
filled=~(t<816|t>=7023 & t<=7900);cal=(t<9010|t>10000);
a=.007*sin(t/137)+.002*sign(cos(t/101));b=.01*sign(cos(t/290));
args={d,filled,cal,event,c,a,b};[v,y,blank]=direction84b(args{:});expected={v,y,blank};
ds=Simulink.SimulationData.Dataset;
for i=1:7
    n=sprintf('u%d',i);add_block('built-in/Inport',[m '/' n],'Port',num2str(i));
    add_line(m,[n '/1'],['Direction/' num2str(i)]);
    ds=ds.addElement(timeseries(args{i},t),n);
end
for i=1:3
    n=sprintf('y%d',i);add_block('built-in/Outport',[m '/' n],'Port',num2str(i));
    add_line(m,['Direction/' num2str(i)],[n '/1']);
end
s=Simulink.SimulationInput(m);out=sim(s.setExternalInput(ds));err=zeros(1,3);
for i=1:3
    x=out.yout{i}.Values.Data(:);
    err(i)=nnz(double(x)~=double(expected{i}));
end
assert(~any(err)&&any(y>0)&&any(y<0)&&~any(y(blank))&&~any(y(~filled|~cal)));
r=struct('frames',numel(t),'discreteErrors',err,'forward',nnz(y>0),'reverse',nnz(y<0),'blank',nnz(blank));
if ~isempty(file)
    f=fopen(file,'w');assert(f>=0);done=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(r,'PrettyPrint',true));
end
disp(r)
end
