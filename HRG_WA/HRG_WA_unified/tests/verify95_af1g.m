function [R,B]=verify95_af1g(dest,cache)
% 连续表头闭环三速试验，分别计算三种读出的角斜率及标度。
% Track C readout comparison only. No direction publisher or retuned head.
if nargin<1,dest=fileparts(mfilename('fullpath'));end
if nargin<2,cache=tempname;end
if ~isfolder(cache),mkdir(cache);end
F=jsondecode(fileread(fullfile(fileparts(which('score91.m')),'fit90.json')));
fit=F(1); assert(fit.mode==1);
[~,m]=case95_af1g(); assert(~bdIsLoaded(m));
load_system(which([m '.slx'])); guard=onCleanup(@()close_system(m,0));
% All sources, sample phase and initial conditions matched within a triplet.
T=[25 0;-30 20;60 -20];
rows={}; budgets={};
for id=1:size(T,1)
    for arm=1:3
        for s=-1:1
            [p,~,tag]=case95_af1g(arm,T(id,1),T(id,2),s,95010+id);
            trace=fullfile(cache,sprintf('af1g95_case%d_arm%d_s%d.mat',id,arm,s));
            if isfile(trace)
                old=load(trace,'p','r'); assert(isequaln(old.p,p)); r=old.r;
            else
                in=input91(m,p,1);
                in=in.setVariable('af1g95_enabled',p.useSigma,'Workspace',m);
                in=in.setVariable('af1g95_pcmScale',2^(max(p.readBits,18)-1),'Workspace',m);
                r=capture91(sim(in),p.frames);
                save(trace,'r','p');
            end
            % Unchanged Mode 1 #90 calibration. Apply to the 1.2..2.2 s window.
            x=bias90(r.az,r.s3,r.phi2,r.temp86,r.uE86,r.thermalOK,...
                fit.coeff,fit.gain,fit.r2phi,p);
            I=r.t>1.2&r.t<=2.2; assert(nnz(I)==1700);
            sec=r.t(I)-mean(r.t(I));
            slope=@(a)1e6*(sec'*a(I))/(sec'*sec);
            axis4=atan2(2*(r.x.*r.y+r.vx.*r.vy),r.x.^2+r.vx.^2-r.y.^2-r.vy.^2);
            da=angle(exp(1i*(r.az-axis4)))*2.5e5;
            rows{end+1}=struct('profile',id,'arm',arm,'chain',tag,'seed',p.seedOffset,...
                'temp0_C',p.tempC,'tempSlope_C_s',p.tempRate,'tempEnd_C',r.temp(end),...
                'rateTruth_urad_s',s*10,'beta_deg',p.betaDeg,'frames',p.frames,...
                'rawNoise_uV',1e6*p.adcRms,'symbolOrEffectiveBits',p.readBits,...
                'filterDelay_ticks',p.feedbackDelay,'delay_us',1e6*p.feedbackDelay/p.fs,...
                'clips',sum(r.clips),'thermalOK',nnz(r.thermalOK(I)),...
                'energyMin',min(r.E(I)),'energyMax',max(r.E(I)),...
                'predTempRMS_C',sqrt(mean((r.predC(I)-r.temp(I)).^2)),...
                'raw_urad_s',slope(-unwrap(r.az)/(4*p.B)),...
                'mechanical_urad_s',slope(-unwrap(axis4)/(4*p.B)),...
                'corrected_urad_s',slope(x),'angleStd_urad',1e6*std(detrend(x(I))),...
                'readStd_urad',std(da(I))); %#ok<AGROW>
            fprintf('C profile%d arm%d s%+d %.4g urad/s, clips %d\n',id,arm,s,rows{end}.corrected_urad_s,rows{end}.clips);
        end
        Z=struct2table([rows{end-2:end}]);
        assert(isequal(Z.rateTruth_urad_s(:)',[-10 0 10]));
        scalePct=100*((Z.corrected_urad_s(3)-Z.corrected_urad_s(1))/20-1);
        zero=Z.corrected_urad_s(2);
        budgets{end+1}=struct('profile',id,'arm',arm,'chain',tag,'temp0_C',p.tempC,...
            'tempSlope_C_s',p.tempRate,'zero_urad_s',zero,'scaleError_pct',scalePct,...
            'readStd_urad',Z.readStd_urad(2),'angleStd_urad',Z.angleStd_urad(2),...
            'thermalOK',sum(Z.thermalOK),'clips',sum(Z.clips),'energyMin',min(Z.energyMin),...
            'energyMax',max(Z.energyMax),'zeroWithin2',abs(zero)<=2,...
            'scaleWithin2pct',abs(scalePct)<=2); %#ok<AGROW>
    end
end
R=struct2table([rows{:}]); B=struct2table([budgets{:}]);
assert(height(R)==27 && height(B)==9);
for id=1:3
    subset=R(R.profile==id,:);
    assert(numel(unique(subset.seed))==1&&range(subset.tempEnd_C)<1e-9);
end
writetable(R,fullfile(dest,'af1g95_closedloop.csv'));
writetable(B,fullfile(dest,'af1g95_budget.csv'));
end
