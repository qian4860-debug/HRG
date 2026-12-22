function collect85c(cache,mode,ids,frames)
% 独立起振、固定种子。缓存用于离线对照，仿真图无需读文件。
root=fileparts(fileparts(which('carrier85_params')));
if ~isfolder(cache),mkdir(cache);end
names={'Continuous','TDM_NonMux','TDM_Mux'};
if nargin<4,frames=[];end
m=['WA85B_' names{mode}];
assert(~bdIsLoaded(m));load_system(fullfile(root,'final',[m '.slx']));done=onCleanup(@()close_system(m,0));
src={'ThermalX','ThermalY','NoiseX','NoiseY'};
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A gain lag valid');
for i=ids
    [p,seed,freeze]=case85c(i);
    if ~isempty(frames),p.frames=frames;end
    in=input85(m,p,mode);in=in.setModelParameter('SimulationMode','accelerator');
    for j=1:4,in=in.setBlockParameter([m '/Condition/Source' src{j}],'Seed',num2str(seed+j));end
    tic;y=sim(in);v=y.yout;assert(v.numElements==numel(keys));r=struct;
    for j=1:numel(keys)
        q=v.getElement(j);data=double(q.Values.Data(:));assert(numel(data)==p.frames+1 && all(isfinite(data)));
        r.(keys{j})=data;
    end
    r.t=(0:p.frames)'/1700;
    save(fullfile(cache,sprintf('m%d_%02d.mat',mode,i)),'p','r','freeze','mode','i','seed');
    fprintf('Mode%d run %d in %.2fs\n',mode,i,toc);
end
end
