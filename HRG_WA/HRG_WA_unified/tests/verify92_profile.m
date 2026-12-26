function D=verify92_profile(dest,rebuild)
% 逐口验收 216 个隔离检定工况，增加错误查表、门限近邻、复合故障。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if nargin<2,rebuild=false;end
root=fileparts(fileparts(mfilename('fullpath')));
if rebuild,build92_profile();end
T=readtable(fullfile(dest,'profile92_table.csv'),'TextType','string');
A=[T.nominal T.loaded T.loadedSlope T.forward T.reverse T.witness T.axisLeak T.slopeCheck T.hold_mHz T.fresh];
names=T.scenario;seeds=T.seed;
for tag=[50 100]
    i=find(T.nominal==tag & T.seed==9200 & T.scenario=="clean");assert(isscalar(i));
    f=T.loaded(i);s=T.loadedSlope(i);
    p=profile92(tag,f,s);assert(max(abs(cell2mat(p)-A(i,:)))<1e-12);
    missing=profile92(tag,f,s,"missing");mismatch=profile92(tag,150-f,s);
    assert(~qual92_ref(missing{:}) && ~qual92_ref(mismatch{:}));
    % 保持两套单元匹配，即使完整串换表与资格输入，档位还应拦截。
    swapped=profile92(150-tag,150-f,s);swapped{1}=tag;
    assert(~qual92_ref(swapped{:}));
    A=[A;cell2mat(missing);cell2mat(mismatch);cell2mat(swapped)]; %#ok<AGROW>
    names=[names;"missing";"wrongTable";"wrongDevice"];seeds=[seeds;zeros(3,1)]; %#ok<AGROW>
    b=[tag tag -.17 tag tag tag 0 -.17 0 1];
    for d=[-1e-9 0 1e-9]
        U=repmat(b,8,1);
        U(1,4:5)=[tag+.0075+d tag-.0075-d];U(2,6)=tag+.01+d;
        U(3,7)=.001+d;U(4,8)=-.17+.00003+d;U(5,9)=2.4+d;
        U(6,4:5)=tag+.01+d;U(7,10)=1+d;U(8,2:6)=[tag+.05+d -.17 repmat(tag+.05+d,1,3)];
        A=[A;U];names=[names;repmat("limit",8,1)];seeds=[seeds;zeros(8,1)]; %#ok<AGROW>
    end
    U=repmat(b,5,1);U(1,7)=-1e-10;U(2,9)=-1e-10;U(3,1)=tag+1;
    U(4,4:10)=[tag+1 tag-1 tag+2 .1 -.1 12 0];U(5,3)=-.3;U(5,8)=-.3;
    A=[A;U];names=[names;"negativeLeak";"negativeAbs";"unregistered";"multi";"outOfRangeSlope"]; %#ok<AGROW>
    seeds=[seeds;zeros(5,1)]; %#ok<AGROW>
    % 非有限元数据只测试 MATLAB 路径，外部 Simulink 端口测试仅输入有限数值。
    for k=1:10
        for v=[NaN Inf -Inf]
            bad=p;bad{k}=v;assert(~qual92_ref(bad{:}));
        end
    end
end
args=num2cell(A,1);[ok,reason]=qual92_ref(args{:});
assert(isequal(T.ok,ok(1:height(T))) && isequal(T.reason,reason(1:height(T))));
m='WA92_Profile';assert(~bdIsLoaded(m));load_system(fullfile(root,'final',[m '.slx']));
shut=onCleanup(@()close_system(m,0));
Y=scalar86_replay(m,args,1);
assert(isequal(size(Y),[size(A,1),2]));
D=table(names,seeds,A(:,1),ok,reason,Y(:,1),Y(:,2),double(ok==Y(:,1) & reason==Y(:,2)),...
    'VariableNames',{'scenario','seed','tag','matlabOK','matlabReason','nativeOK','nativeReason','equal'});
D=[D array2table(A(:,2:end),'VariableNames',{'loaded','slope','F','R','W','leak','slopeCheck','hold_mHz','fresh'})];
writetable(D,fullfile(dest,'profile92_native.csv'));
assert(height(D)==280 && all(D.equal==1) && all(D.nativeOK(D.scenario=="multi")==0));
fprintf('WA92_Profile: %d rows, %d signal checks, %d mismatches\n',height(D),numel(Y),nnz(~D.equal));
end
