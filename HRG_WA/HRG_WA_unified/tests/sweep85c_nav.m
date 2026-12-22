function sweep85c_nav(cache,mode,ids)
% 独立起振、固定种子。缓存用于离线对照，仿真图无需读文件。
root=fileparts(fileparts(mfilename('fullpath')));
if ~isfolder(cache),mkdir(cache);end
names={'Continuous','TDM_NonMux','TDM_Mux'};
tag='NavC_';path='/Carrier';
m=['WA85C_Nav_' names{mode}];
assert(~bdIsLoaded(m));load_system(fullfile(root,'final',[m '.slx']));done=onCleanup(@()close_system(m,0));
src={'ThermalX','ThermalY','NoiseX','NoiseY'};
keys=strsplit('ix iy qx qy E s3 az phi2 lead x y vx vy clips temp upperX upperY feed_A gain lag valid');
keys=[keys strsplit('held ready corrAng rate80 rate480 refUse angleValid dirValid epoch anglePublished directionPublished accepted code angleBound blank cmHealthy cmReason bias probeCode cmValid common domain temp86 q86 common86 thermalOK ap86 uE86 phase86 U86 boundOK residual86 reason86 witness86')];
for i=ids
    [p,seed,freeze]=case85c(i);in=input85(m,p,mode);in=in.setModelParameter('SimulationMode','accelerator');
    in=in.setVariable('freeze86',freeze,'Workspace',m);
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
