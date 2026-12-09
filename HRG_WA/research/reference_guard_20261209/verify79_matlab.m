function verify79_matlab(project,folder)
% 独立读取端点与机电波形。在每帧方向、观测可用、参考隔离和反号确认完全一致时才通过。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
prior=fullfile(project,'research','prl_serial_soc_20261208');addpath(prior,'-end')
cal=jsondecode(fileread(fullfile(prior,'timing76_fit.json')));
q=jsondecode(fileread(fullfile(folder,'timing79_cases.json')));
s=jsondecode(fileread(fullfile(folder,'timing79_digests.json')));
count=0;frames=0;
for cid=1:numel(q.cases)
    event=q.cases(cid);source=q.sensors(event.sensor);
    for row=1:12
        [az,s3,phi,ref,valid,raw,z,d]=load79_case(project,folder,source,event,row);
        for mode=0:2
            [~,ready,~,~,~,~,blocked,~,confirmed,~,~,dir]=split79_estimate(az,s3,phi,ref,valid,raw,cal,mode,z,d);
            hash=java.security.MessageDigest.getInstance('SHA-256');
            hash.update(int8(dir+1+4*ready+8*blocked+16*confirmed));
            key=lower(reshape(dec2hex(typecast(hash.digest(),'uint8'),2)',1,[]));
            k=(cid-1)*36+mode*12+row;
            assert(strcmp(key,s{k}),'Mismatch case %d row %d mode %d',cid,row,mode)
            count=count+1;frames=frames+numel(az);
        end
    end
    if mod(cid,20)==0, fprintf('Checked %d cases, %d records\n',cid,count);end
end
assert(count==5544 && count==numel(s))
fid=fopen(fullfile(folder,'timing79_matlab.json'),'w','n','UTF-8');assert(fid>=0);
g=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(struct('records',count,'frames',frames,'mismatches',0)));
disp('MATLAB79_PASS')
end
