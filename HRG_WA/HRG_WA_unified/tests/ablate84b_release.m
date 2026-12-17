function report=ablate84b_release(project,extra,fresh,dest)
% 第二阶段短脉冲方向消融。固定报文、噪声、速度窗与同源观测，仅切换短事件、消隐或方向确认。
% 输入是工程根目录、两个物理缓存目录和 JSON 文件名。诊断支路不用于实际发布。
root=fileparts(fileparts(mfilename('fullpath')));
old=path;done=onCleanup(@()path(old)); %#ok<NASGU>
for f={'Parameter','readout','tests','fixtures'},addpath(fullfile(root,f{1}));end
p=wa84b_params();off=p;off.useSmall=0;
assert(p.N==425);
sets={'extra','fresh'};dirs={extra,fresh};
arms={'oldConfirm','final','noSmall','noBlank'};
report=struct('release',version('-release'),'skip',3400,'tracksPerSet',96);
for set=1:2
    total=zeros(4,6);
    for row=1:12
        for lag=[0 20]
            for kind={'clean','pulse','phase','common'}
                s=case84_blind(project,dirs{set},row,kind{1},lag);
                seed=884061+100*row;if set==2,seed=897061+100*row;end
                s=add84_common(s,struct('seed',seed));
                b=run84b_case(s,p);a=run84b_case(s,off);
                % 冷起首次 ready 对应 816 帧满窗，后续恢复在 680 帧亮起，尚差 136 帧。
                k=(1:numel(b.ready))';ready=logical(b.ready);
                starts=ready & ~[false;ready(1:end-1)];
                full=ready & (cumsum(starts)==1 | k-cummax(k.*starts)>=136);
                gate=abs(b.rate80-b.rate480)<=s.cal.zThr & abs(b.rate480)>s.cal.dThr;
                q=sign(b.rate480).*gate.*full.*b.calibrated;
                [~,confirmed,blank]=direction84b(q,full,b.calibrated,b.edge,b.code,b.rate80,b.rate480);
                assert(isequal(confirmed,b.directionPublished) && isequal(blank,b.blank));
                muted=q.*~blank;
                legacy=muted.*(muted==[zeros(p.N,1);muted(1:end-p.N)]);
                [~,unmuted]=direction84b(q,full,b.calibrated,zeros(size(q)),b.code,b.rate80,b.rate480);
                variants={legacy,confirmed,a.directionPublished,unmuted};
                % 只在最后计数时引入真值。运动帧分母含所有未发布帧。
                y=sign(s.rateTrue(:));post=k>3400;moving=post & y~=0;
                still=post & s.pol==0;idle=post & s.pol~=0 & y==0;
                for j=1:4
                    x=variants{j};
                    total(j,:)=total(j,:)+[nnz(moving & x==y),nnz(moving),nnz(post & x.*y<0),...
                        nnz(still & x~=0),nnz(idle & x~=0),nnz(idle)];
                end
            end
        end
    end
    for j=1:4
        r=total(j,:);
        report.(sets{set}).(arms{j})=struct('same',r(1),'moving',r(2),'rate',r(1)/r(2),...
            'reverse',r(3),'staticBad',r(4),'mixedZero',r(5),'idle',r(6));
    end
    disp(sets{set});disp(total)
end
if nargin>=4 && ~isempty(dest)
    fid=fopen(dest,'w','n','UTF-8');assert(fid>=0);
    closeFile=onCleanup(@()fclose(fid)); %#ok<NASGU>
    fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
end
end
