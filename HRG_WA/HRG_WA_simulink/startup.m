% 仅加入全角模型自己的模块目录，不递归导入旧版本、缓存及外部工程。
waRoot=fileparts(mfilename('fullpath'));
addpath(waRoot);
for waPart={'Heading','sense','drive','orthogonal','Parameter','final','readout','tools'}
    waDir=fullfile(waRoot,waPart{1});
    if isfolder(waDir), addpath(waDir,'-end'); end
end
clear waRoot waPart waDir
