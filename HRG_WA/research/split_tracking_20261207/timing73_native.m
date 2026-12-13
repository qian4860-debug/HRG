function timing73_native(folder)
% 第73号原生I/Q观测支路。每步为一帧，输入仅含四倍角(rad)及有符号S3。
% 输出为保持频差(mHz)、可用标志、待积分的静止偏置(rad/s)。真值只用于模型外评分。
arguments
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
% 独立标量 SLX 为拓扑源，仿真完成后再按编号恢复离线评分表。
addpath(fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))),'tools','wa82'));
m='hrg_split73_native';
file=wa82_parameters(m,folder);
load_system(file);
guard=onCleanup(@()close_system(m,0));
cal=jsondecode(fileread(fullfile(folder,'timing73_fit.json')));
ws=get_param(m,'ModelWorkspace');assignin(ws,'minS',cal.min_sensitivity);
assignin(ws,'nom',cal.s3(:,2)');assignin(ws,'slope',(cal.s3(:,3)-cal.s3(:,1))'/12);
assignin(ws,'b0',cal.bias(:,2)');assignin(ws,'b1',(cal.bias(:,3)-cal.bias(:,1))'/12);
assignin(ws,'b2',(cal.bias(:,3)+cal.bias(:,1)-2*cal.bias(:,2))'/72);
save_system(m,file);clear guard
load_system(file);guard=onCleanup(@()close_system(m,0)); %#ok<NASGU>
bl=find_system(m,'LookUnderMasks','all','Type','Block');
assert(~any(ismember(get_param(bl,'BlockType'),{'MATLABFcn','InterpretedMATLABFcn','MATLABSystem','S-Function','FromWorkspace'})));
assert(isempty(find_system(m,'SFBlockType','MATLAB Function')));
% 各条独立冷启动，含降频、名义、升频、盲角和留出角的正反向、静止记录。
cases=[1 1;1 5;1 7;4 7;4 16;5 9;6 17];t=(0:20399)';err=zeros(size(cases,1),3);eligible=zeros(size(cases,1),1);
for k=1:size(cases,1)
    fp=fopen(fullfile(folder,sprintf('timing73_b%d.bin',cases(k,1))),'r','ieee-le');assert(fp>=0);
    g=onCleanup(@()fclose(fp));assert(fseek(fp,(cases(k,2)-1)*20400*16,'bof')==0);
    x=fread(fp,[20400 2],'double');clear g
    [f,ok,b]=split73_estimate(x(:,1),x(:,2),cal);
    in=Simulink.SimulationInput(m);o=wa82_sim(in.setExternalInput([t x]));y=o.yout;
    assert(isequal(size(y),[20400 3]));err(k,:)=max(abs(y-[f ok b]),[],1);
    eligible(k)=sum(y(8501:end,2));disp([cases(k,:) err(k,:) eligible(k)]);
end
assert(all(err(:,1)<1e-9 & err(:,2)==0 & err(:,3)<1e-12) && eligible(4)==0);
out=struct('block_row',cases,'frames',numel(t)*size(cases,1),'max_abs_errors',err,'eligible_post_step',eligible);
fid=fopen(fullfile(folder,'timing73_native.json'),'w','n','UTF-8');assert(fid>=0);
g=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(out));clear g
disp('NATIVE73_PASS');
end
