function verify80_matlab(project,folder)
% 第80号免总线显式信号 MATLAB 独立核验脚本：
% 对 timing80_parity_fixtures.json 中的全部 24 组跨库夹具（含 #79 留出集 + #80 镜像毛刺/阶跃 +
% #80 真实物理频差脉冲/阶跃 + 遗留旁路），独立运行 split80_estimate.m 并与 Python guard80.py 逐比特比对 SHA-256 与浮点数值。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
p76=fullfile(project,'research','prl_serial_soc_20261208');
p79=fullfile(project,'research','reference_guard_20261209');
addpath(folder,p79,'-end');

cal=jsondecode(fileread(fullfile(p76,'timing76_fit.json')));
fxDoc=jsondecode(fileread(fullfile(folder,'timing80_parity_fixtures.json')));
c79Doc=jsondecode(fileread(fullfile(p79,'timing79_cases.json')));
fixtures=fxDoc.fixtures;
nFx=numel(fixtures);

maxHeldErr=0; maxRateErr=0; totalFrames=0; shaMismatches=0;
rows=cell(nFx,1);
for i=1:nFx
    if iscell(fixtures), fx=fixtures{i}; else, fx=fixtures(i); end
    [az,s3,ph,fRef,vFlag,raw]=load80_fixture(folder,p79,fxDoc.sensors,c79Doc,fx);
    [held,ready,bias,rip,corr,lead,iso,corrob,resync,pred,r80,r480,dirOut]= ...
        split80_estimate(az,s3,ph,fRef,vFlag,raw,cal,logical(fx.guard_en),double(fx.g_rec),double(fx.z_thr),double(fx.d_thr)); %#ok<ASGLU>

    code=uint8((dirOut+1)+4*double(ready)+8*double(iso)+16*double(corrob)+32*double(resync));
    md=java.security.MessageDigest.getInstance('SHA-256');
    md.update(code);
    dig=typecast(md.digest(),'uint8');
    sha=lower(reshape(dec2hex(dig,2).',1,[]));

    eHeld=abs(held(end)-double(fx.expected_held_last));
    eRate=abs(sqrt(mean(r480.^2))-double(fx.expected_rate480_rms));
    shaOk=strcmp(sha,fx.expected_sha);
    if ~shaOk, shaMismatches=shaMismatches+1; end
    maxHeldErr=max(maxHeldErr,eHeld);
    maxRateErr=max(maxRateErr,eRate);
    totalFrames=totalFrames+numel(az);

    fprintf('[%2d/%2d] %-38s | sha=%d eHeld=%.2e eRate=%.2e iso=%d dirNZ=%d\n', ...
        i,nFx,fx.name,shaOk,eHeld,eRate,nnz(iso),nnz(dirOut));
    assert(shaOk,'SHA mismatch on %s: got %s expected %s',fx.name,sha,fx.expected_sha);
    assert(eHeld<=1e-11 && eRate<=1e-11,'Numeric mismatch on %s: eHeld=%.3e eRate=%.3e',fx.name,eHeld,eRate);
    rows{i}=struct('name',fx.name,'frames',numel(az),'sha_match',shaOk, ...
        'held_last_err',eHeld,'rate480_rms_err',eRate,'iso_frames',nnz(iso),'dir_nz',nnz(dirOut));
end

out=struct('experiment',80,'fixtures',nFx,'total_frames',totalFrames, ...
    'sha_mismatches',shaMismatches,'max_held_last_err',maxHeldErr,'max_rate480_rms_err',maxRateErr, ...
    'passed',(shaMismatches==0 && maxHeldErr<=1e-11 && maxRateErr<=1e-11),'rows',[rows{:}]);
fid=fopen(fullfile(folder,'timing80_matlab.json'),'w','n','UTF-8'); assert(fid>=0);
c=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(out));
clear c
fprintf('VERIFY80_MATLAB_PASS fixtures=%d frames=%d maxHeldErr=%.3e maxRateErr=%.3e\n', ...
    nFx,totalFrames,maxHeldErr,maxRateErr);
end

function [az,s3,ph,fRef,vFlag,raw]=load80_fixture(folder,p79,sens80,c79Doc,fx)
if strcmp(fx.source,'holdout79')
    meta=jsondecode(fileread(fullfile(p79,[fx.dataset '.json'])));
    nf=meta.frames;
    fid=fopen(fullfile(p79,[fx.dataset '.bin']),'rb','ieee-le'); assert(fid>=0);
    c=onCleanup(@()fclose(fid));
    rawD=fread(fid,nf*3*12,'double'); clear c
    arr=reshape(rawD,nf,3,12);
    az=arr(:,1,fx.row); s3=arr(:,2,fx.row); ph=arr(:,3,fx.row);
    raw=-unwrap(az)/(4*meta.B); raw=raw-raw(1);
    ev=c79Doc.cases(fx.case_id);
    src=c79Doc.sensors(ev.sensor);
    ix=double(src.index(:)); p=double(src.phase(:));
    if strcmp(ev.kind,'absent')
        p(:)=NaN;
    elseif startsWith(ev.kind,'gap')
        p(ix>=3*1700 & ix<5*1700)=NaN;
    end
    if ev.amp~=0
        k=find(ix>=ev.event,1,'first');
        if strcmp(ev.kind,'step'), p(k:end)=p(k:end)+ev.amp/1000.0;
        else, p(k)=p(k)+ev.amp/1000.0; end
    end
    [fRef,vFlag]=from_ref_matlab(nf,ix,p,strcmp(ev.kind,'absent'));
else
    meta=jsondecode(fileread(fullfile(folder,[fx.dataset '.json'])));
    nf=meta.frames;
    fid=fopen(fullfile(folder,[fx.dataset '.bin']),'rb','ieee-le'); assert(fid>=0);
    c=onCleanup(@()fclose(fid));
    rawD=fread(fid,nf*3*12,'double'); clear c
    arr=reshape(rawD,nf,3,12);
    az=arr(:,1,fx.row); s3=arr(:,2,fx.row); ph=arr(:,3,fx.row);
    raw=-unwrap(az)/(4*meta.B); raw=raw-raw(1);
    if strcmp(fx.source,'new80_b1')
        s=sens80.b1_base;
    elseif strcmp(fx.source,'new80_real_pulse')
        s=sens80.b2_real_pulse;
    else
        s=sens80.b3_real_step;
    end
    ix=double(s.index(:)); p=double(s.phase(:));
    if fx.amp_mrad~=0
        k3=find(ix>=3.0*1700,1,'first');
        k7=find(ix>=7.25*1700,1,'first');
        if strcmp(fx.kind,'step')
            p(k3:end)=p(k3:end)+fx.amp_mrad/1000.0;
            p(k7:end)=p(k7:end)-fx.amp_mrad/1000.0;
        else
            p(k3)=p(k3)+fx.amp_mrad/1000.0;
            p(k7)=p(k7)-fx.amp_mrad/1000.0;
        end
    end
    [fRef,vFlag]=from_ref_matlab(nf,ix,p,false);
end
end

function [fRef,vFlag]=from_ref_matlab(n,ix,p,isAbsent)
% 与 split74.py from_reference 及 load79_case.m 逐拍一致
fRef=50.0*ones(n,1);
for j=2:numel(ix)
    fRef(ix(j)+1:min(n,ix(j)+425))=(p(j)-p(j-1))*1700e3/(2*pi*425);
end
if isAbsent, fRef(:)=NaN; end
vFlag=double(isfinite(fRef));
fRef(~isfinite(fRef))=50.0;
end
