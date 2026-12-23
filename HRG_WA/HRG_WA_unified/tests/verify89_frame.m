function out=verify89_frame()
% 第89号时延子实验。角速度与温度均不作回归量。原生图仅接四个标量 I/Q。
dest=fileparts(mfilename('fullpath'));m='WA89_FrameProbe';
assert(~bdIsLoaded(m),'请先保存并关闭 %s',m);
load_system(fullfile(fileparts(dest),'final',[m '.slx']));
done=onCleanup(@()close_system(m,0));w=get_param(m,'ModelWorkspace');
p=params87(0,2);fs=p.fs/p.frame;assert(fs==1700);
% 独立脉冲注入。预热后给 Ix 加 1/8，其余输入为零。按输出积分求群延时。
probe=zeros(48,4);probe(:,1)=1;probe(17,1)=1.125;
d=zeros(1,3);power=d;probeErr=d;
kernel={1,[1 2 3 4 3 2 1]/16,[4 5 6 7 0 -1 -2 -3]/16};
for j=1:3
    setTest(w,j,.25);
    y=scalar86_replay(m,num2cell(probe,1),fs);h=8*(y(17:end,1)-1);
    assert(sum(h)==1 && isequal(h(1:numel(kernel{j}))',kernel{j}) && ~any(h(numel(kernel{j})+1:end)));
    d(j)=(0:numel(h)-1)*h/sum(h);power(j)=h'*h;
    probeErr(j)=max(verify(y,probe,kernel{j},.25,p));
end
assert(isequal(d,[0 3 0]));
% 原 M2 读窗中心至下次驱动中心为半帧。phi2 对应两倍相位。
timing=(p.frame+400-2000)/p.frame;
suggested=(timing+d)/2;
id=[1 2 2 3 3];gain=suggested([1 1 2 3 2]);
branch=["direct" "H7" "H7_PRL" "P8" "P8_double"];
[X,phaseRef,name,allRows,score]=stimuli(fs);
rows=cell(numel(id)*numel(name),13);pos=0;
for k=1:numel(id)
    j=id(k);setTest(w,j,gain(k));
    y=scalar86_replay(m,num2cell(X,1),fs);
    delta=verify(y,X,kernel{j},gain(k),p);
    for a=1:numel(name)
        % 以真实输入相位在后半帧的值评分。参考相位仅在模型外使用。
        ix=score(:,a);
        e=.5*angle(exp(1i*(y(ix,12)+2*y(ix,13)-2*phaseRef(ix))));
        pos=pos+1;
        rows(pos,:)={name(a),branch(k),d(j),suggested(j),gain(k),power(j),numel(ix),...
            mean(e),sqrt(mean(e.^2)),max(abs(e)),max(abs(sqrt(y(ix,9))-1)),...
            max(delta(allRows(:,a))),probeErr(j)};
    end
end
out=cell2table(rows,'VariableNames',{'scenario','branch','delay_frames','prl_expected','prl_used',...
    'noise_variance_gain','n_score','phase_mean_rad','phase_rms_rad','phase_peak_rad',...
    'amp_peak_frac','native_max_abs','probe_max_abs'});
% 窄带标定独立于评分。检查正负号、补偿及重复补偿，动态结果不参与调参。
s=out(out.scenario=="plus018",:);delay=3*2*pi*.18/fs;
assert(abs(s.phase_mean_rad(2)+delay)<1e-9 && abs(s.phase_mean_rad(5)-delay)<1e-7);
assert(max(s.phase_peak_rad([1 3 4]))<1e-7);
assert(max([out.native_max_abs;out.probe_max_abs])<1e-10);
writetable(out,fullfile(dest,'frame89.csv'));disp(out);
end

function setTest(w,j,lead)
assignin(w,'v87_equal',double(j~=1));assignin(w,'usePredict89',double(j==3));assignin(w,'prlLead',lead);
end

function [X,phaseRef,name,allRows,score]=stimuli(fs)
% 每段第一秒用于稳态建立，第二秒评分。频跳和故障发生在第二秒起点。
name=["plus018" "minus018" "plus1125" "jump" "fm8" "phase_fault"];
allRows=reshape(1:2*fs*numel(name),2*fs,[]);score=allRows(fs+1:end,:);
t=(-fs:fs-1)'/fs;r=t+.5/fs;
phase=@(x)2*pi*[.18*x -.18*x 11.25*x .18*x-2.18*max(x,0) ...
    .18*x+3/(2*pi*8)*sin(2*pi*8*x) .18*x];
phi=phase(t);phaseRef=phase(r);phaseRef=phaseRef(:);
phi(fs+(1:6),end)=phi(fs+(1:6),end)+.02;
% 椭圆幅值为 1，S3 非零。固定驻波角可独立检验公共相位。
b=.5*asin(.00921);z=exp(1i*phi(:))*[exp(-1i*b) exp(1i*b)]/sqrt(2);
X=[real(z) imag(z)];X(1,:)=0;
end

function diffMax=verify(y,X,h,lead,p)
% 独立 FIR 卷积和复数控制律，逐拍覆盖预热、切换及全部 13 口。
Z=complex(X(:,1:2),X(:,3:4));A=filter(h,1,Z);
if numel(h)>1,A(1:numel(h),:)=Z(1:numel(h),:);end
E=sum(abs(A).^2,2);den=max(.001,sqrt(E));
s3=2*imag(conj(A(:,1)).*A(:,2))./den.^2;
az=atan2(2*real(conj(A(:,1)).*A(:,2)),abs(A(:,1)).^2-abs(A(:,2)).^2);
phi2=angle(sum(A.^2,2));
estimated=filter(1/64,[1 -63/64],angle(exp(1i*diff([0;phi2]))));advance=lead*estimated;
rad=min(p.capture,max(-p.capture,pi*p.f0/p.Q+p.agc*(1-sqrt(E))))./den;
f=rad.*A+1i*p.quad*s3.*[A(:,2) -A(:,1)];f=f.*exp(1i*advance);
off=sqrt(E)<.0005;f(off,:)=repmat([p.seedX p.seedY],nnz(off),1);
f=f*(-4*pi*p.f0*p.q0/(p.b*p.driveGain*.25));
M=[real(A) imag(A) real(f) imag(f) E s3 az phi2 advance];
assert(isequal(size(M),size(y)) && all(isfinite(y),'all'));
diffMax=max(abs(y-M),[],2);
end
