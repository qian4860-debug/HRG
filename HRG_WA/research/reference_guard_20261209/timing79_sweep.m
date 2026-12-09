function timing79_sweep(project,folder,workers)
% 第79号物理留出集。复用已验收的78号闭环计算，协议和输出只在独立目录生成。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
    workers (1,1) double {mustBeInteger,mustBeNonnegative}=6
end
addpath(fullfile(project,'research','reference_margin_20261209'),'-end');
% 旧入口按固定文件名读取协议。隔离临时目录，避免覆盖开发组波形。
scratch=tempname(folder);
mkdir(scratch)
copyfile(fullfile(folder,'timing79_protocol.json'),fullfile(scratch,'timing78_protocol.json'));
timing78_sweep(project,scratch,workers)
for i=1:2
    for j=1:2
        for ext={'.json','.bin'}
            tail=sprintf('_s%d_p%d%s',i,j,ext{1});
            movefile(fullfile(scratch,['timing78' tail]),fullfile(folder,['timing79' tail]));
        end
    end
end
delete(fullfile(scratch,'timing78_protocol.json'))
rmdir(scratch)
end
