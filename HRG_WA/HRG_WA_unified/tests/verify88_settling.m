function report=verify88_settling()
% 第88号单C/V子实验。统一端接、时基、源相位和量化。固定极点与已知极点上界分列。
here=fileparts(mfilename('fullpath'));root=fileparts(here);m='WA88_Settling';
p=piezoHeadPara();a=afeConvPara();F=a.frame;
assert(p.fs==a.fs && p.fs/p.f0==800 && a.latency==5 && F==3200);
assert(~bdIsLoaded(m),'请先关闭 %s',m);
names=["ideal" "inj03" "inj3" "cp20" "ron" "cv18" "cv22" "joint" "equalPole" "overload" "hold17" "hold194" "hold214" "hold23" "white"];
% RonX/Y [ohm], CpX/Y [pF], QinjX/Y [pC], fc [Hz], added white noise [V rms].
same=1/(2*pi*20000*720e-12)-1000;
cases=[10 10 720 720 0 0 20000 0
       10 10 720 720 .3 -.3 20000 0
       10 10 720 720 3 -3 20000 0
       10 10 576 864 .3 -.3 20000 0
       10 500 720 720 .3 -.3 20000 0
       10 10 720 720 .3 -.3 18000 0
       10 10 720 720 .3 -.3 22000 0
       10 500 576 864 .3 -.3 18000 0
       same same 720 720 .3 -.3 20000 0
       10 10 720 720 12 -12 20000 0
       10 10 720 720 .3 -.3 17000 0
       10 10 720 720 .3 -.3 19400 0
       10 10 720 720 .3 -.3 21400 0
       10 10 720 720 .3 -.3 23000 0
       10 10 720 720 0 0 20000 50e-6];
beta=(0:5.625:84.375)';N=numel(beta);A=numel(names);
old=rng;restore=onCleanup(@()rng(old));rng(8801,'twister');
params=repelem(cases,N*F,1);angleDeg=repmat(repelem(beta,F),A,1);
k=repmat((0:F-1)',A*N,1);drive=2*pi*p.f0*p.q0*cos(2*pi*(k-1200)/800+.23);
X=[drive.*cosd(2*angleDeg) drive.*sind(2*angleDeg) params(:,1:7) params(:,8).*randn(size(k,1),2)];
clear params k drive angleDeg
load_system(fullfile(root,'AFE_ADC',[m '.slx']));shut=onCleanup(@()close_system(m,0));
Y=scalar86_replay(m,num2cell(X,1),p.fs);M=settling88(X);
assert(isequal(size(Y),size(M)) && all(isfinite(Y),'all'));
report=struct('release',version('-release'),'seed',8801,'cases',A,'beta_deg',beta',...
    'ticks',size(X,1),'latency_samples',a.latency,'cv_max_V',max(abs(M(:,1:3)-Y(:,1:3)),[],'all'),...
    'adc_clip_valid_different',nnz(M(:,4:11)~=Y(:,4:11)),...
    'projection_all_ticks_max_V',max(abs(M(:,12:15)-Y(:,12:15)),[],'all'));
disp(report);
assert(report.cv_max_V<1e-12 && report.adc_clip_valid_different==0 && report.projection_all_ticks_max_V<1e-10);
assert(nnz(Y(:,10))==N*A*800 && nnz(Y(:,11))==N*A*800 && ~any(Y(:,10)&Y(:,11)));
clear X M
w0=2*pi/800;sigma=50e-6;
% all rows use the same per-sample post-C/V white noise budget. The expected
% complex noise norm is sigma*norm(W(1:2,:),'fro'), not just 1/sqrt(N).
modes=["dualLS" "singleLS" "discard32" "discard64" "discard128" "discard192" "discard256" ...
    "discard400" "dualNom" "singleNom" "dualKnown" "singleKnown" "wrongTime" "singleD2" "dualD2"];
skip=[0 0 32 64 128 192 256 400 0 0 0 0 0 0 0];tableRows={};endError=0;
for c=1:A
    r=(c-1)*N*F+(1:N*F);adc=reshape(Y(r,4:6),F,N,3);clip=reshape(Y(r,7:9),F,N,3);
    bs=deg2rad(beta);P=cases(c,:);tc=1/(2*pi*P(7));te=(P(1:2)+p.rRead).*P(3:4)*1e-12;
    Vnom=2*pi*p.f0*p.q0*a.Rcv*abs(response((p.rRead+p.rOn)*p.cp,1/(2*pi*a.fcv),a.Ts,w0));
    for j=1:numel(modes)
        mth=modes(j);dual=startsWith(mth,"dual");len=800*(1+dual);
        proj=endsWith(mth,"Nom") || endsWith(mth,"Known") || mth=="wrongTime" || endsWith(mth,"D2");
        known=endsWith(mth,"Known");d=skip(j);n=(d:len-1)';z=zeros(N,2);noise=zeros(1,2);peak=0;
        for ax=1:2
            idx=1201+n+a.latency+800*(ax-1)*(~dual)-a.latency*(mth=="wrongTime");
            ch=ax*dual+3*(~dual);v=adc(idx,:,ch);
            D=[cos(w0*n) sin(w0*n) ones(numel(n),1)];
            if proj
                if known,e=te(ax);f=tc;else,e=(p.rOn+p.rRead)*p.cp;f=1/(2*pi*a.fcv);end
                if abs(e/f-1)<1e-8, first=n.*exp(-n*a.Ts/e);else,first=exp(-n*a.Ts/e);end
                D=[D first exp(-n*a.Ts/f)]; %#ok<AGROW>
                if endsWith(mth,"D2")
                    rho=n*a.Ts/f;D=[D rho.*exp(-rho) rho.^2.*exp(-rho)]; %#ok<AGROW>
                end
            end
            W=pinv(D);W=W(1,:)-1i*W(2,:);noise(ax)=norm(W);
            z(:,ax)=transpose(W*v);
            if mth=="singleNom" || mth=="singleD2"
                col=12+2*(mth=="singleD2");
                ix=(c-1)*N*F+(0:N-1)'*F+idx(end);
                endError=max(endError,max(abs(Y(ix,col)-1i*Y(ix,col+1)-z(:,ax))));
            end
            peak=max(peak,cond(D));
        end
        % Known poles remove the transient only. Axial transfer mismatch stays visible.
        theta=atan2(2*real(z(:,1).*conj(z(:,2))),abs(z(:,1)).^2-abs(z(:,2)).^2)/4;
        err=angle(exp(4i*(theta-bs)))/4*1e6;
        leakage=20*log10(abs(z(1,2)/z(1,1))); % exact zero -> -Inf, ADC resolution limited
        phase=rad2deg(angle(z(beta==22.5,2)/z(beta==22.5,1)));
        gain=rms(noise);snr=20*log10(Vnom/(sigma*gain));loss=20*log10(gain/(2/sqrt(1600)));
        if dual,sat=nnz(clip(1206:2805,:,1:2));else,sat=nnz(clip(1206:2805,:,3));end
        row={names(c),mth,P(1),P(2),P(3),P(4),P(5),P(6),P(7),P(8)*1e6,d,len-d,sat,...
            max(abs(err)),rms(err),leakage,phase,peak,gain,snr,loss};
        tableRows=[tableRows;row]; %#ok<AGROW>
    end
end
S=cell2table(tableRows,'VariableNames',{'scenario','method','ronX_ohm','ronY_ohm','cpX_pF','cpY_pF',...
    'qX_pC','qY_pC','fc_Hz','added_noise_uVrms','discard','used_per_axis','clip_samples',...
    'angle_peak_urad','angle_rms_urad','y_over_x_at_beta0_dB','diff_phase_at_22deg5_deg','design_cond',...
    'iq_noise_gain','snr_at_50uV_dB','cost_vs_dualLS_dB'});
report.projection_end_max_V=endError;assert(endError<1e-10);
% Paired noise check on native ADC voltages, identical stimulus and known quantizer.
% Use X and Y jointly, report measured and idealised SNR separately.
a0=reshape(Y(1:N*F,4:6),F,N,3);a1=reshape(Y(end-N*F+1:end,4:6),F,N,3);
methods=["dualLS" "singleLS" "dualNom" "singleNom" "discard256" "dualD2" "singleD2"];
rows=cell(numel(methods),5);
for j=1:numel(methods)
    dual=startsWith(methods(j),"dual");n=(256*(j==5):800*(1+dual)-1)';
    D=[cos(w0*n) sin(w0*n) ones(numel(n),1)];
    if endsWith(methods(j),"Nom") || endsWith(methods(j),"D2"),D=[D exp(-n*a.Ts/((p.rRead+p.rOn)*p.cp)) exp(-n*a.Ts*2*pi*a.fcv)];end %#ok<AGROW>
    if endsWith(methods(j),"D2")
        rho=n*a.Ts*2*pi*a.fcv;D=[D rho.*exp(-rho) rho.^2.*exp(-rho)]; %#ok<AGROW>
    end
    W=pinv(D);W=W(1,:)-1i*W(2,:);power=0;noise=0;
    for ax=1:2
        ch=ax*dual+3*(~dual);idx=1206+n+800*(ax-1)*(~dual);
        power=power+sum(abs(W*a0(idx,:,ch)).^2);noise=noise+sum(abs(W*(a1(idx,:,ch)-a0(idx,:,ch))).^2);
    end
    rows(j,:)={methods(j),sqrt(power/N),sqrt(noise/(2*N)),10*log10(2*power/noise),...
        S.snr_at_50uV_dB(S.scenario=="ideal" & S.method==methods(j))};
end
L=cell2table(rows,'VariableNames',{'method','vector_signal_V','per_axis_added_noise_V','pair_SNR_dB','theory_SNR_dB'});
% Physical validity gates. Model equality still required in the overloaded branch.
q=@(s,t) S.angle_peak_urad(S.scenario==s&S.method==t);
assert(all(S.clip_samples(S.scenario=="overload")>0) && ~any(S.clip_samples(S.scenario=="ideal")));
assert(q("ideal","singleNom")<10 && q("ideal","singleLS")>1000 && q("ideal","wrongTime")>q("ideal","singleNom"));
assert(abs(S.cost_vs_dualLS_dB(S.scenario=="ideal"&S.method=="singleLS")-10*log10(2))<1e-10);
writetable(S,fullfile(here,'settling88_sweep.csv'));writetable(L,fullfile(here,'settling88_noise.csv'));
fid=fopen(fullfile(here,'settling88_check.json'),'w','n','UTF-8');assert(fid>0);
finish=onCleanup(@()fclose(fid));fprintf(fid,'%s\n',jsonencode(report,'PrettyPrint',true));
disp(L);disp(S(S.method=="singleNom",[1 13 14 16 21]));
end

function H=response(te,tc,T,w)
% Exact complex stationary transfer, used only to set a common white-noise budget.
a=exp(-T/te);b=exp(-T/tc);z=exp(-1i*w);k=(a-b)*te/(te-tc);
H=(1-b+k*((1-a)*z/(1-a*z)-1))/(1-b*z);
end
