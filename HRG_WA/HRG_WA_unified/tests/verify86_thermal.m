function T=verify86_thermal(cache,dest)
% 独立留出的36条载波轨。逐帧比较双源观测的七个标量口，并把实测系数送入独立全通原图。
% 温度、Q和驱动命令只用于评分。全通在载波采样率工作，不在已校正的同步解调器叠加相移。
names={'Continuous','TDM_NonMux','TDM_Mux'};rows=struct([]);
X=[];coeff=[];n=12800;fs=5440000;tick=(0:n-1)'/fs;
for m=1:3
    model=['WA86_Thermal_' names{m}];assert(~bdIsLoaded(model));load_system(model);
    done=onCleanup(@()close_system(model,0));
    for k=1:12
        a=load(fullfile(cache,sprintf('full86_m%d_%d.mat',m,k)));r=a.r;p=a.p;
        args={r.phi2,r.az,r.s3,r.E};
        [temp,q,common,ok,ap,ue,lag,cap]=thermo86(args{:},m);
        est=[temp q common ok ap ue lag];
        out=scalar86_replay(model,args,1700);assert(isequal(size(est),size(out)) && all(isfinite(out),'all'));
        diff=max(abs(out-est),[],1);
        tail=r.t>.5;assert(all(ok(tail)==1));valid=ok==1;
        % 两重矩形窗的中心在169.5帧，包含一拍差分的半拍。
        center=r.temp-p.tempRate*169.5/1700;
        nominal=p.dfHz+p.f0*p.tempSlope*(r.temp(end)-25);
        % 相位参考仅构造独立测试台的接收波形。用相同的离散一阶极点，不预设全通相位。
        rate=p.f0+nominal;w=2*pi*rate/fs;
        pole=exp(-2*pi*20000/(fs*(1+.002*(r.temp(end)-25))));
        angleCV=angle((1-pole)/(1-pole*exp(-1i*w)));
        X=[X;sin(2*pi*rate*tick+angleCV)]; %#ok<AGROW>
        coeff=[coeff;repelem(ap(end-3:end),3200)]; %#ok<AGROW>
        % 消融能量对频率牵引的修正。用固定名义驱动力，保留相同窗和频差投影。
        c=thermo86_params(m);z=ue/c.radialNom;
        f0=(common/1000).*(1+c.pull1*z)+(c.pull0-c.df25*c.pull1)*z;
        only=25+((f0-c.pull0+c.df25*c.pull1)/(1+c.pull1)-c.df25)/c.slope;
        rec=struct('mode',m,'id',k,'T_C',p.tempC,'Q',p.Q,'frames',p.frames,'eligible',nnz(valid),...
            'first_ms',1000*r.t(find(valid,1)),'maxErr_C',max(abs(temp(valid)-r.temp(valid))),...
            'aligned_C',max(abs(temp(valid)-center(valid))),'tail_C',max(abs(temp(tail)-r.temp(tail))),...
            'fixedPull_C',max(abs(only(tail)-r.temp(tail))),'maxQ_pct',100*max(abs(q(valid)/p.Q-1)),...
            'tailQ_pct',100*max(abs(q(tail)/p.Q-1)),'capDiff',max(abs(cap(2:end)-r.UEraw(2:end))),...
            'continuous',max(diff),'validDiff',nnz(ok~=out(:,4)),'clips',sum(r.clips),...
            'rateHz',rate,'coeff',ap(end),'lagErr_deg',(lag(end)-angleCV)*180/pi);
        if isempty(rows),rows=rec;else,rows(end+1)=rec;end %#ok<AGROW>
    end
    clear done
    fprintf('Thermal m%d evaluated\n',m);
end
T=struct2table(rows);model='WA86_AllPass';assert(~bdIsLoaded(model));load_system(model);
done=onCleanup(@()close_system(model,0)); %#ok<NASGU>
Y=scalar86_replay(model,{X,coeff},fs);
y=zeros(size(X));y(1)=coeff(1)*X(1);
for j=2:numel(y),y(j)=X(j-1)+coeff(j)*(X(j)-y(j-1));end
for j=1:height(T)
    I=(j-1)*n+(1:n);
    T.apDifference(j)=max(abs(y(I)-Y(I)));
    % 每组取最后3200拍，最小二乘求相对正弦的幅相，避免非整周期泄漏。
    ix=n-3199:n;phase=2*pi*T.rateHz(j)*tick(ix);
    v=[sin(phase) cos(phase) ones(numel(ix),1)]\Y(I(ix));
    T.amplitude(j)=hypot(v(1),v(2));T.phaseResidual_deg(j)=atan2d(v(1),-v(2));
end
writetable(T,fullfile(dest,'thermal86.csv'));
disp(max(T{:,{'maxErr_C','tail_C','maxQ_pct','tailQ_pct','capDiff','continuous','validDiff','apDifference'}}));
disp(max(abs(T.phaseResidual_deg)));
assert(all(T.continuous<1e-7 & T.validDiff==0 & T.capDiff<1e-10 & T.clips==0));
assert(all(T.apDifference<1e-10 & abs(T.phaseResidual_deg)<.05 & T.maxErr_C<.5));
end
