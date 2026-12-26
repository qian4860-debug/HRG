function R=ring91(dest)
% 第91号，隔离标定。有预先测得的两条模态轴，分别激励、停驱，使用共同稳定时钟。
% 两次衰减时谐振子均温，温度计与 I/Q 链独立。此程序只模拟解调后复包络。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if ~isfolder(dest),mkdir(dest);end
saved=rng;clean=onCleanup(@()rng(saved));
spec=[100 -.17;50 -.17;50 -.14];rows={};detail={};controls={};
for seed=9100:9111
    for j=1:size(spec,1)
        split=spec(j,1);slope=spec(j,2);
        [trial,Q]=simulate(split,slope,seed,0,0);
        est=infer(trial);
        rows{end+1}=score(est,split,slope,seed); %#ok<AGROW>
        for k=1:numel(trial)
            detail{end+1}=struct('split_mHz',split,'slope',slope,'seed',seed,...
                'train',trial(k).train,'physical_C',Q(k),'meter_C',trial(k).meter,...
                'mode1_Hz',est.f(k,1),'mode2_Hz',est.f(k,2),...
                'split_mHz_obs',est.d(k),'common_Hz_obs',est.cm(k),...
                'predCommon_Hz',est.pred(k),'commonResidual_mHz',1e3*(est.cm(k)-est.pred(k))); %#ok<AGROW>
        end
    end
    % 负对照。两模态顺次测量时，第二次测量共模暗漂 4 mHz 与频差不可分离。
    % 另一组在每次激励后引入 1% 同相邻模响应，检查“独立轴”失效的影响。
    for caseNo=1:2
        drift=.004*(caseNo==1);leak=.01*(caseNo==2);
        trial=simulate(100,-.17,seed,drift,leak);
        item=score(infer(trial),100,-.17,seed);
        item.offset2_mHz=1e3*drift;item.neighbour=leak;
        controls{end+1}=item; %#ok<AGROW>
    end
end
R=struct2table([rows{:}]);D=struct2table([detail{:}]);C=struct2table([controls{:}]);
assert(all(isfinite([R.estSplit_mHz;R.estSlope;D.commonResidual_mHz])));
assert(height(R)==36 && nnz(D.train)==72 && nnz(~D.train)==144);
assert(max(abs(R.splitErr_mHz))<.01 && max(abs(R.slopeErr))<5e-5);
assert(all(C.splitErr_mHz(C.offset2_mHz>0)>3.9));
writetable(R,fullfile(dest,'ring91.csv'));writetable(D,fullfile(dest,'ring91_points.csv'));
writetable(C,fullfile(dest,'ring91_controls.csv'));
end

function [data,T]=simulate(split_mHz,slope,seed,offset2,leak)
% 物理常量和扰动为仿真假设。11 uV 每轴每帧，独立高斯热计噪声 2 mK。
% 同种子下各组复用相同噪声和温度扰动，形成配对对照。
rng(seed,'twister');T=[-40 85 -20 0 25 55]';t=(0:3399)'/1700;
f0=6800;Q=30000;A=.25*exp(-pi*f0*t/Q);sig=11e-6;
for k=1:numel(T)
    data(k).train=k<=2;data(k).meter=T(k)+.002*randn();data(k).time=t; %#ok<AGROW>
    f=.2+slope*(T(k)-25)+[-1 1]*split_mHz/2000;
    for j=1:2
        offset=offset2*(j==2);initial=2*pi*rand();
        wave=exp(1i*(initial+2*pi*(f(j)+offset)*t));
        neighbour=exp(1i*(initial+2*pi*(f(3-j)+offset)*t));
        data(k).z(:,j)=A.*(wave+leak*neighbour)+sig*(randn(size(t))+1i*randn(size(t)));
    end
end
end

function e=infer(data)
% 估计器只接收时间、复观测、独立温度计和训练标志。相位截距逐次独立。
training=[data.train]';temp=[data.meter]';e.f=zeros(numel(data),2);
for k=1:numel(data)
    t=data(k).time;
    for j=1:2
        v=data(k).z(:,j);w=abs(v).^2;phase=unwrap(angle(v));
        tc=t-(w'*t)/sum(w);
        e.f(k,j)=sum(w.*tc.*phase)/(2*pi*sum(w.*tc.^2));
    end
end
e.d=1e3*(e.f(:,2)-e.f(:,1));e.cm=mean(e.f,2);
e.split=mean(e.d(training));
X=[ones(numel(temp),1) temp-25];c=X(training,:)\e.cm(training);
e.slope=c(2);e.pred=X*c;
e.holdSplit=max(abs(e.d(~training)-e.split));
e.holdCommon=max(abs(e.cm(~training)-e.pred(~training)))*1e3;
end

function s=score(e,split,slope,seed)
s=struct('split_mHz',split,'slope',slope,'estSplit_mHz',e.split,'estSlope',e.slope,...
    'seed',seed,'splitErr_mHz',e.split-split,'slopeErr',e.slope-slope,...
    'holdSplit_mHz',e.holdSplit,'holdCommon_mHz',e.holdCommon);
end
