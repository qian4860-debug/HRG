function [x,rf,valid,raw,meta,row]=load78_case(project,folder,sensor,j,source)
% 统一从原始记录和合成相位端点复算，不将运动极性或真实频差传入估计器。
name=sensor.dataset;dir=folder;cols=3;
if startsWith(name,'timing76'),dir=fullfile(project,'research','prl_serial_soc_20261208');end
if startsWith(name,'timing77'),dir=fullfile(project,'research','prl_route_20261208');cols=4;end
meta=jsondecode(fileread(fullfile(dir,[name '.json'])));n=meta.frames;row=meta.rows(j);
fid=fopen(fullfile(dir,[name '.bin']),'r','ieee-le');assert(fid>=0);c=onCleanup(@()fclose(fid));
assert(fseek(fid,(j-1)*n*cols*8,'bof')==0);x=fread(fid,[n 3],'double');
ix=sensor.index(:)+1;v=sensor.phase(:);
assert(isequal(ix,(213:425:n)'));
if strcmp(source,'gap'),v(ix-1>=5100 & ix-1<8500)=nan;end
if strcmp(source,'jump'),k=find(ix-1>=5100,1);v(k)=v(k)+.005;end
rf=50*ones(n,1);
for k=2:numel(ix)
    rf(ix(k):min(n,ix(k)+424))=(v(k)-v(k-1))*1700*1000/(2*pi*425);
end
if strcmp(source,'absent'),rf(:)=nan;end
valid=double(isfinite(rf));rf(~valid)=0;raw=-(unwrap(x(:,1))-x(1,1))/(4*meta.B);
end
