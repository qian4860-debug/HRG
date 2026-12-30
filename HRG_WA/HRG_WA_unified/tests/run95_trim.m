function run95_trim(cache,dest,parts,project)
% 沿用冻结输入运行独立校准对照，文件名与基线分开。
% Separate artifact names: do not replace the frozen results.
if nargin<3,parts=1:6;end
if nargin<4,project=fileparts(fileparts(fileparts(mfilename('fullpath'))));end
out=fullfile(cache,'trim');if ~isfolder(out),mkdir(out);end
folder=fullfile(out,'scores');if ~isfolder(folder),mkdir(folder);end
m='WA95_CalCIC_M2_N200';load_system(m);cl=onCleanup(@()close_system(m,0));
for k=parts
 files=dir(fullfile(cache,sprintf('B%d_*.mat',k)));
 assert(numel(files)==15*(k<=4)+4*(k>4));
 for j=1:numel(files)
    name=files(j).name;if isfile(fullfile(out,name)),continue,end
    x=load(fullfile(cache,name),'p','b','chip','dm');
    in=input95_pipe(m,x.p,x.b,x.chip,x.dm);
    co=cal95_pipe(x.chip);
    for f=fieldnames(co)',in=in.setVariable(f{1},co.(f{1}),'Workspace',m);end
    [x.r,x.mp]=capture94(sim(in),x.p.frames);
    save(fullfile(out,name),'-struct','x');
    fprintf('Trim %s\n',name);
 end
end
if isequal(parts,1:6)
 score95_pipe(out,folder,project,parts);
 for tag={'traces','pairs','bounds','events'}
    copyfile(fullfile(folder,['pipe95_' tag{1} '.csv']),fullfile(dest,['trim95_' tag{1} '.csv']));
 end
 [~,a]=cal95_pipe(2217);[~,b]=cal95_pipe(2255);writetable([a;b],fullfile(dest,'trim95_coeffs.csv'));
end
end
