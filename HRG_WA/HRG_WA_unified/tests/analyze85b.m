function [T,C]=analyze85b(cache,project,dest)
% 先独立标定，再对相同波形计算不同补偿。真值只用于离线评价。
root=fileparts(fileparts(mfilename('fullpath')));
if ~isfolder(dest),mkdir(dest);end
F=select85b(cache,fullfile(dest,'fit85b.json'));fixed=jsondecode(fileread(fullfile(root,'tests','fit85b.json')));
for m=1:3,assert(max(abs(F(m).coeff-fixed(m).coeff))<1e-5);end
one=fit85b(cache,'',1,3);
base=fullfile(project,'HRG_WA_unified','tests');
old=jsondecode(fileread(fullfile(base,'fit85.json')));L=readtable(fullfile(base,'limits85.csv'));P=readtable(fullfile(base,'transfer85.csv'));
cases=struct([]);temps=struct([]);
for m=1:3
    for i=[4:17 20 21 31:34]
        a=load(fullfile(cache,sprintf('m%d_%02d.mat',m,i)));r=a.r;p=a.p;
        A=sqrt(r.x.^2+r.vx.^2+r.y.^2+r.vy.^2);
        if ismember(i,[13 14])
            last=find(abs(A-1)>.05,1,'last');if isempty(last),last=0;end
            orig=L(L.mode==m & L.caseID==i-8,:);
            rec=struct('mode',m,'temp_C',p.tempC,'oldPhysical',orig.finalAmplitude,'newPhysical',A(end),...
                'observed',sqrt(r.E(end)),'settle_ms',(last+1)/1.7,'tailWorst_pct',100*max(abs(A(end-169:end)-1)),...
                'cvGain',r.gain(end),'cvLag_rad',r.lag(end),'clips',sum(r.clips));
            if isempty(temps),temps=rec;else,temps(end+1)=rec;end %#ok<AGROW>
            continue
        end
        [o,q]=replay85b(r,project,m,fixed,0);
        raw=-unwrap(r.az)/(4*p.B);
        z=bias85b(r.az,r.s3,r.phi2,r.gain);
        single=bias85b(r.az,r.s3,r.phi2,r.gain,one(m).coeff);
        obs=struct('az',r.az(2:end),'s3',r.s3(2:end),'phi2',r.phi2(2:end));
        legacy=run84c_case(nav85_inputs(obs,project,old(m).fit));
        idx=r.t>1;u=o.directionPublished(idx);v=sign(p.omega);
        slope=@(y)rate(r.t(idx),y(idx));
        score=struct('mode',m,'id',i,'temp_C',p.tempC,'slope_C_s',p.tempRate,'E0',p.E0,'beta_deg',p.betaDeg,...
            'omega_urad_s',1e6*p.omega,'raw_urad_s',slope(raw),'timeFitAfterPilot',slope(legacy.corrAng),...
            'physicalOnly',slope(z),'singleTrack',slope(single),'corrected',slope(o.corrAng),...
            'same',nnz(u==v & v~=0),'reverse',nnz(u*v<0),'stillWrong',nnz(u~=0 & v==0),...
            'angleValid',nnz(o.angleValid(idx)),'domain',nnz(o.domain(idx)),...
            'oldTimeFitWrong',nnz(legacy.directionPublished(idx)~=0 & v==0),'clips',sum(r.clips),...
            'packets',nnz(o.accepted),'probeAlarm',nnz(q.reason),'legacyActivity',nnz(q.previousReason==6),'healthTrips',nnz(o.cmReason==6),...
            'witnessMax_mHz',max(abs(q.witnessError(o.accepted~=0))));
        if isempty(cases),cases=score;else,cases(end+1)=score;end %#ok<AGROW>
    end
end
T=struct2table(cases);C=struct2table(temps);
writetable(T,fullfile(dest,'cases85b.csv'));writetable(C,fullfile(dest,'extreme85b.csv'));
U=T(T.mode==3 & T.id<=9,:);
assert(isequal(P.caseID,U.id-3));P.corrected=U.corrected;P.newWrong=U.stillWrong;P.newAngle=U.angleValid;
writetable(P,fullfile(dest,'transfer85b.csv'));
for m=1:3
    for j=1:3
        centers=[11 16 32];center=centers(j);R=T(T.mode==m & abs(T.id-center)<=1,:);w=R.corrected;
        result(3*(m-1)+j)=struct('mode',m,'center',center,'zero',w(2),'diffError_pct',100*abs((w(3)-w(1))/20-1),...
            'same',sum(R.same),'reverse',sum(R.reverse),'stillWrong',sum(R.stillWrong)); %#ok<AGROW>
    end
end
M=struct2table(result);writetable(M,fullfile(dest,'motion85b.csv'));disp(M);disp(C);disp(P);
fig=figure('Visible','off','Color','w','Position',[50 50 1230 790]);clean=onCleanup(@()close(fig));
tiledlayout(2,2,'Padding','compact','TileSpacing','compact');
nexttile;bar([P.estimated_urad_s,P.corrected]);yline(0);grid on
title('Stationary transfer   |   TDM shared');ylabel('Output (urad/s)');xticklabels({'Seed','+0.1 C','-0.1 C','0 deg','45 deg','Flat'});
legend('85','85B','Location','northwest');
nexttile;bar([P.wrongStill,P.newWrong]);ylim([0 1800]);grid on;title('False directions   |   1700 frames each');
xticklabels({'Seed','+0.1 C','-0.1 C','0 deg','45 deg','Flat'});ylabel('Frames');
nexttile;bar(100*([C.oldPhysical C.newPhysical]-1));grid on;yline(5,'--');yline(-5,'--');
title('Mechanical amplitude   |   -40 / +85 C');ylabel('Error (%)');xticklabels({'C -','C +','N -','N +','M -','M +'});
legend('85','85B','Location','southeast');
nexttile;bar(reshape(M.same,3,3)'/34);ylim([0 110]);grid on;
title('Correct direction   |   moving frames');xticklabels({'Continuous','NonMux','Mux'});ylabel('Published (%)');
legend('Nominal','31 deg','19 deg','Location','southoutside','Orientation','horizontal');
exportgraphics(fig,fullfile(dest,'transfer85b.png'),'Resolution',135);
end

function x=rate(t,y)
a=polyfit(t,y,1);x=1e6*a(1);
end
