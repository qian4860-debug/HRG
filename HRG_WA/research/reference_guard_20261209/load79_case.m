function [az,s3,phi,ref,valid,raw,threshold,agree] = load79_case(project,folder,source,event,row)
% 离线读取同一行内按通道连续存储的列。逐路读入，时序接口不打包。
name=source.dataset;cols=3;
if startsWith(name,'timing76')
    base=fullfile(project,'research','prl_serial_soc_20261208');
elseif startsWith(name,'timing77')
    base=fullfile(project,'research','prl_route_20261208');cols=4;
elseif startsWith(name,'timing78')
    base=fullfile(project,'research','reference_margin_20261209');
else
    base=folder;
end
meta=jsondecode(fileread(fullfile(base,[name '.json'])));n=meta.frames;
fid=fopen(fullfile(base,[name '.bin']),'r','ieee-le');assert(fid>=0);
g=onCleanup(@()fclose(fid));
assert(fseek(fid,(row-1)*cols*n*8,'bof')==0)
az=fread(fid,n,'double');s3=fread(fid,n,'double');phi=fread(fid,n,'double');
assert(numel(phi)==n)
raw=-(unwrap(az)-az(1))/(4*meta.B);
threshold=meta.Z(2,1);agree=meta.D(2);
% 仅夹具使用注入时刻和幅度，保护算法看不到这些信息。
ix=source.index(:);v=source.phase(:);
assert(isequal(ix,(212:425:n-1)'))
if startsWith(event.kind,'gap'),v(ix>=5100 & ix<8500)=NaN;end
if event.amp~=0
    k=find(ix==event.event,1);assert(~isempty(k))
    if strcmp(event.kind,'step')
        v(k:end)=v(k:end)+event.amp/1000;
    else
        v(k)=v(k)+event.amp/1000;
    end
end
ref=50*ones(n,1);
for k=2:numel(ix)
    ref(ix(k)+1:min(n,ix(k)+425))=(v(k)-v(k-1))*1700e3/(2*pi*425);
end
if strcmp(event.kind,'absent'),ref(:)=NaN;end
valid=double(isfinite(ref));ref(~valid)=0;
end
