function sweep85b(cache,mode,ids,linked)
% 独立起振、固定种子。缓存用于离线对照，仿真图无需读文件。
root=fileparts(fileparts(mfilename('fullpath')));
if ~isfolder(cache),mkdir(cache);end
names={'Continuous','TDM_NonMux','TDM_Mux'};
if linked,tag='Nav_';path='/Carrier';else,tag='';path='';end
m=['WA85B_' tag names{mode}];
assert(~bdIsLoaded(m));load_system(fullfile(root,'final',[m '.slx']));done=onCleanup(@()close_system(m,0));
src={'ThermalX','ThermalY','NoiseX','NoiseY'};
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A gain lag valid');
if linked,keys=[keys strsplit('held ready corrAng rate80 rate480 refUse angleValid dirValid epoch anglePublished directionPublished accepted code angleBound blank cmHealthy cmReason bias probeCode cmValid common domain')];end
for i=ids
    [p,seed,freeze]=case85b(i);in=input85(m,p,mode);in=in.setModelParameter('SimulationMode','accelerator');
    if linked,in=in.setVariable('freeze86',freeze,'Workspace',m);end
    for j=1:4,in=in.setBlockParameter([m path '/Condition/Source' src{j}],'Seed',num2str(seed+j));end
    tic;y=sim(in);v=y.yout;assert(v.numElements==numel(keys));r=struct;
    for j=1:numel(keys)
        q=v.getElement(j);data=double(q.Values.Data(:));assert(numel(data)==p.frames+1 && all(isfinite(data)));
        r.(keys{j})=data;
    end
    r.t=(0:p.frames)'/1700;
    save(fullfile(cache,sprintf('%sm%d_%02d.mat',tag,mode,i)),'p','r','freeze','mode','i','seed');
    fprintf('Mode%d %s run %d in %.2fs\n',mode,tag,i,toc);
end
end
