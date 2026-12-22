function sweep86_thermal(cache,mode,ids)
% 从原载波图的径向激励限幅器引出命令用于独立核对。只改内存副本，源图始终不落盘。
if nargin<3,ids=1:12;end
if ~isfolder(cache),mkdir(cache);end
names={'WA85B_Continuous','WA85B_TDM_NonMux','WA85B_TDM_Mux'};
m=names{mode};assert(~bdIsLoaded(m));load_system(m);guard=onCleanup(@()close_system(m,0));
c=[m '/ColdStartup_PRL'];
add_block('built-in/Outport',[c '/UEraw'],'Port','10','PortDimensions','1');
add_line(c,'Cap/1','UEraw/1');
add_block('built-in/Outport',[m '/UEraw'],'Port','22','PortDimensions','1');
add_line(m,'ColdStartup_PRL/10','UEraw/1');
temp=[-40 -20 5 25 52 85];beta=[22 5 40 27 60 71];
for id=ids
    p=carrier85_params();i=ceil(id/2);p.frames=1020;p.tempC=temp(i);
    p.Q=p.Q*(1-.2*(mod(id,2)==0));p.E0=1e-6;p.betaDeg=beta(i);
    p.tempRate=.04*(-1)^i;p.omega=1e-5*(-1)^i;
    seed=864000+10*i+mode*100;
    in=input85(m,p,mode);
    in=in.setModelParameter('SimulationMode','accelerator');
    src={'ThermalX','ThermalY','NoiseX','NoiseY'};
    for j=1:4,in=in.setBlockParameter([m '/Condition/Source' src{j}],'Seed',num2str(seed+j));end
    tic;y=sim(in);v=y.yout;assert(v.numElements==22);
    keys=strsplit('E s3 az phi2 clips temp UEraw');indices=[5 6 7 8 14 15 22];r=struct();
    for j=1:numel(keys)
        z=v{indices(j)}.Values.Data;r.(keys{j})=double(z(:));
        assert(numel(z)==p.frames+1 && all(isfinite(z(:))));
    end
    r.t=(0:p.frames)'/1700;
    save(fullfile(cache,sprintf('full86_m%d_%d.mat',mode,id)),'p','mode','seed','id','r');
    fprintf('Mode %d / %d in %.2f s\n',mode,id,toc)
end
end
