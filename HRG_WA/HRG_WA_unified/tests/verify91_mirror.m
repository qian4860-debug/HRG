function [T,P]=verify91_mirror(project,dest,rebuild)
% 原生连续、分时复用双链载波闭环。50 mHz 基线导航采用 #90 的 MATLAB 回放、门限及标定。
root=fileparts(fileparts(mfilename('fullpath')));
if nargin<1,project=fileparts(root);end
if nargin<2,dest=fullfile(root,'tests');end
if nargin<3,rebuild=false;end
fits=jsondecode(fileread(fullfile(fileparts(which('calibrate90_two_temp')),'fit90.json')));
T=table;P=table;
for mode=[1 3]
    for n=[200 256]
        if rebuild,build91_mirror(mode,n);end
        [~,m]=mirror91case(mode,n,2,0);
        assert(~bdIsLoaded(m));load_system(fullfile(root,'final',[m '.slx']));
        guard=onCleanup(@()close_system(m,0));
        for id=2:3
            for j=-1:1
                tic; p=mirror91case(mode,n,id,j);
                r=capture91(sim(input91(m,p,mode)),p.frames);
                o=replay90(r,project,mode,fits,0);
                I=r.t>1.2+1e-12 & r.t<=2.2+1e-12;assert(nnz(I)==1700);
                [rate,noise]=ols(r.t(I),o.angle_corr(I));
                L=r.t>1+1e-12 & r.t<=2+1e-12;
                early=ols(r.t(L),o.angle_corr(L));
                d=o.direction(I);good=sum(j~=0 & d==j);rev=sum(j*d<0);
                fls=sum(j==0 & d~=0);valid=sum(o.angleValid(I));clips=sum(r.clips);
                beta=p.betaDeg;fs=p.fs;seed=p.seedOffset;prl=p.prl;phiTrim=p.phiTrim;
                T=[T;table(mode,n,fs,beta,seed,prl,phiTrim,j,early,rate,noise,good,rev,fls,valid,clips)]; %#ok<AGROW>
                fprintf('%s beta=%g j=%d rate=%.5f valid=%d good=%d %.1fs\n',m,beta,j,rate,valid,good,toc);
            end
            a=T(end-2:end,:);zero=a.rate(2);scale=(a.rate(3)-a.rate(1))/20;
            earlyZero=a.early(2);earlyScale=(a.early(3)-a.early(1))/20;
            good=sum(a.good);rev=sum(a.rev);fls=sum(a.fls);valid=sum(a.valid);clips=sum(a.clips);
            pass=abs(zero)<=2 && abs(scale-1)<=.02 && good==3400 && rev==0 && fls==0 && valid==5100 && clips==0;
            P=[P;table(mode,n,fs,beta,earlyZero,earlyScale,zero,scale,good,rev,fls,valid,clips,pass)]; %#ok<AGROW>
            writetable(T,fullfile(dest,'mirror91_rows.csv'));writetable(P,fullfile(dest,'mirror91.csv'));
        end
        clear guard
    end
end
assert(height(T)==24 && height(P)==8);
end
function [rate,noise]=ols(t,x)
t=t-mean(t);x=(x-mean(x))*1e6;
rate=(t'*x)/(t'*t);noise=std(x-rate*t);assert(isfinite(rate+noise));
end
