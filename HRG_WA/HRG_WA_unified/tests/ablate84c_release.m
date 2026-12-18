function report=ablate84c_release(project,cache,dest)
% 第84号第三阶段短脉冲方向恢复消融。只切换 earlyDir，事件判据、共模自检、角输出保持不变。
% 原第84B组已参与筛查，不作独立验证。分母计算含拒判和等待帧，不以缩减分母提高覆盖。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,cache=fullfile(tempdir,'WA84B_check');end
if nargin<3,dest=fullfile(root,'tests');end
prev=path;restore=onCleanup(@()path(prev)); %#ok<NASGU>
for d={'readout','tests','Parameter','fixtures'},addpath(fullfile(root,d{1}));end
p=wa84c_params();off=p;off.earlyDir=0;
n=0;total=zeros(2,8);extra=0;lost=0;
for row=1:12
    for lag=[0 20]
        for k={'clean','pulse','phase','common'}
            s=case84_blind(project,cache,row,k{1},lag);
            s=probe84c(add84_common(s,struct('seed',897061+100*row)));
            f=run84c_case(s,off);a=run84c_case(s,p);
            for key=fieldnames(f)'
                name=key{1};
                if ~ismember(name,{'blank','dirValid','directionPublished'})
                    assert(isequal(a.(name),f.(name)),name);
                end
            end
            assert(~any(a.blank & ~f.blank));
            post=(1:numel(s.rateTrue))'>3400;speed=sign(s.rateTrue(:));
            mv=post & speed~=0;still=post & s.pol==0;idle=post & ~mv & s.pol~=0;
            arms={f,a};n=n+1;
            for j=1:2
                r=arms{j};y=r.directionPublished;
                total(j,:)=total(j,:)+[nnz(mv),nnz(mv & y==speed),nnz(mv & y.*speed<0),...
                    nnz(still & y~=0),nnz(idle & y~=0),nnz(post & r.blank),nnz(post & r.angleValid),nnz(post)];
            end
            extra=extra+nnz(mv & a.directionPublished==speed & f.directionPublished~=speed);
            lost=lost+nnz(mv & f.directionPublished==speed & a.directionPublished~=speed);
        end
    end
end
report=struct('release',version('-release'),'tracks',n,'addedCorrect',extra,'lostCorrect',lost);
names={'fixed425','adaptive'};
for j=1:2
    t=total(j,:);
    report.(names{j})=struct('moving',t(1),'correct',t(2),'sameRate',t(2)/t(1),'reverse',t(3),...
        'staticBad',t(4),'mixedZero',t(5),'blank',t(6),'postAngle',t(7),'post',t(8));
end
assert(n==96 && total(2,2)-total(1,2)==extra-lost && all(total(:,1)==598400));
% 精确计时点。只有同号趋势持续且独立证据充分时可提前恢复。输出有效性还受净票门控。
t=(0:1399)';x=ones(size(t));hit=t==700;d=.01*x;
args={x,x,x,hit,hit,d,d,hit,hit,.011*x,p};
[~,~,b]=direction84c(args{:});assert(isequal(find(b),find(t>=700 & t<836)));
report.eligibleBlank=nnz(b);
for j=1:5
    z=args;
    if j==1,z{8}=~x;elseif j==2,z{9}=~x;elseif j==3,z{10}=.01*x;elseif j==4,z{7}=.019*x;else,z{11}=off;end
    [~,~,b]=direction84c(z{:});assert(isequal(find(b),find(t>=700 & t<1125)));
    report.guardedBlank(j)=nnz(b);
end
if ~isempty(dest)
    f=fopen(fullfile(dest,'release84c.json'),'w','n','UTF-8');assert(f>=0);
    closer=onCleanup(@()fclose(f)); %#ok<NASGU>
    fprintf(f,'%s\n',jsonencode(report,'PrettyPrint',true));
end
disp(total)
end
