function verify73_matlab(project,folder)
% 重拟合独立静止数据，复算每条轨迹五种方法的逐帧方向与可用状态，与Python列序哈希比对。
arguments
    project (1,:) char=fileparts(fileparts(fileparts(mfilename('fullpath'))))
    folder (1,:) char=fileparts(mfilename('fullpath'))
end
addpath(fullfile(project,'research','causal_rate_windows_20261128'), ...
    fullfile(project,'research','matched_direction_windows_20261130'),'-end');
read=@(n)jsondecode(fileread(fullfile(folder,n)));
cal=read('timing73_fit.json');refs=read('timing73_reference.json');
score=read('timing73_score.json');methods={'legacy50','new50','reference','iq','oracle'};
[c,t]=signals(folder,0);maxFit=0;
for j=1:3
    sel=find([c.rows.split]==cal.knots(j));X=[];Y=[];k=(0:3399)'/1700;k=k-mean(k);
    for i=sel(:)'
        a=t(6801:end,1,i);s=t(6801:end,2,i);
        basis=[ones(size(a)) cos(a) sin(a) cos(2*a) sin(2*a)];
        X(end+1,:)=mean(basis,1); %#ok<AGROW>
        x=-unwrap(a)/(4*c.B);
        Y(end+1,:)=[k'*(x-mean(x))/(k'*k) mean(s)]; %#ok<AGROW>
    end
    fit=X\Y;maxFit=max(maxFit,max(abs(fit-[cal.bias(:,j) cal.s3(:,j)]),[],'all'));
end
assert(maxFit<1e-12);
n=20400;tick=(0:n-1)'/1700;count=0;
for block=1:6
    [c,t]=signals(folder,block);
    for j=1:numel(c.rows)
        row=c.rows(j);a=t(:,1,j);s=t(:,2,j);
        z=refs([refs.block]==block & [refs.split]==row.split);assert(isscalar(z));
        raw=-(unwrap(a)-a(1))/(4*c.B);
        X=[ones(n,1) cos(a) sin(a) cos(2*a) sin(2*a)];
        for h=1:5
            allow=(1:n)'>=816;
            switch h
                case 1,bias=X*c.weights;
                case 2,bias=X*cal.bias(:,2);
                case 3,[~,allow,bias]=split73_estimate(a,s,cal,z.phase);
                case 4,[~,allow,bias]=split73_estimate(a,s,cal);
                case 5
                    % 仅离线诊断对照允许访问真实频差。真值不进入两个工作估计器。
                    f=(row.split-50)/6;w=[f*(f-1)/2;1-f*f;f*(f+1)/2];
                    bias=X*cal.bias(:,2);bias(8501:end)=X(8501:end,:)*cal.bias*w;
            end
            angle=raw-[0;cumsum(bias(1:end-1))/1700];
            [rates,ready]=timing59_rates(tick,angle,true(n,1),1/1700,[.08 .24 .48]);
            [~,d]=timing62_release(rates,ready,c.D(:)',c.Z);
            dir=d(:,2);dir(~allow)=0;
            count=count+1;r=score.records(count);
            assert(r.block==block && strcmp(r.method,methods{h}) && r.angle==row.angle && r.split==row.split && r.polarity==row.polarity);
            dig=java.security.MessageDigest.getInstance('SHA-256');
            dig.update(int8(dir+1+4*allow));key=lower(reshape(dec2hex(typecast(dig.digest(),'uint8'),2)',1,[]));
            assert(strcmp(key,r.decision_sha256),'逐帧方向或可用状态不一致，组%d 轨迹%d 方法%d',block,j,h);
        end
    end
    fprintf('Checked block %d, %d comparisons.\n',block,count);
end
assert(count==810);
result=struct('fit_abs_delta',maxFit,'comparisons',count,'frames_checked',n*count,'digest_mismatches',0);
fp=fopen(fullfile(folder,'timing73_matlab.json'),'w','n','UTF-8');assert(fp>=0);
g=onCleanup(@()fclose(fp));fprintf(fp,'%s\n',jsonencode(result));
end

function [c,t]=signals(folder,i)
% 小端双精度，每条先存全部四倍角、再存全部S3。
path=fullfile(folder,sprintf('timing73_b%d',i));c=jsondecode(fileread([path '.json']));
fid=fopen([path '.bin'],'r','ieee-le');assert(fid>=0);g=onCleanup(@()fclose(fid));
t=reshape(fread(fid,inf,'double'),c.frames,2,[]);
end
