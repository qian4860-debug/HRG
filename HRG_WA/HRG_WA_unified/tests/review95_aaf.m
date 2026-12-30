function S=review95_aaf(dest)
% 从独立试验表重算标称点、扫频及 Mode 1 同表头预算。
% Reload Track C records, cross-check their keys and independently score the
% stated design-point test. No new carrier simulation or recalibration.
if nargin<1,dest=fileparts(mfilename('fullpath'));end
loadT=@(name)readtable(fullfile(dest,name),'TextType','string');
V=loadT('aaf95_sweep.csv'); B=loadT('af1g95_budget.csv');
R=loadT('af1g95_closedloop.csv'); H=loadT('af1g95_chain.csv');
P=jsondecode(fileread(fullfile(dest,'protocol95.json')));
J=jsondecode(fileread(fullfile(dest,'af1g95_pair_strict.json')));
assert(J.count==2 && J.forbidden==0 && J.matrix_gains==0 && J.non_scalar==0);
assert(P.C.at200NominalAbsMradStrictLess==.05);
assert(isequal(P.C.AAF_kHz(:)',[120 200 300])&&isequal(P.C.tolerancePct(:)',1:5));
assert(height(V)==435 && all(V.validFrames==400) && all(V.nativeDiscDiff==0) && all(V.nativeMaxContErr<1e-9));
assert(all(abs(abs(V.trueCV_mrad-V.nativeCV_mrad)-V.diffErrEnd_mrad)<1e-12));
assert(all((V.diffErrEnd_mrad<.05)==V.phasePass) && all((V.phasePass&V.alarmFrames==0)==V.cleanPass));
% Cross-channel exact factorization holds on this fixture only because every
% frame is valid, each case resets, and the observer states are per channel.
% Validate against both measured diagonals before building the 2-D budget.
C={};
for fc=[120 200 300]
    W=V(V.nominal_kHz==fc,:); q=W(W.pattern=="nominal",:);
    assert(height(q)==1 && height(W)==145);
    for pattern=["common","opposite","Aonly","Bonly"]
        set=W(W.pattern==pattern,:);
        assert(height(set)==36 && all(ismember([-5:-1 1:5],set.tolA_pct+double(pattern=="Bonly")*set.tolB_pct)));
    end
    a=sortrows([q; W(W.pattern=="Aonly",:)],'tolA_pct');
    b=sortrows([q; W(W.pattern=="Bonly",:)],'tolB_pct');
    assert(isequal(a.tolA_pct,b.tolB_pct)&&numel(unique(a.tolA_pct))==37);
    d=a.tolA_pct;
    z=a.nativeCV_mrad+b.nativeCV_mrad'-q.nativeCV_mrad;
    [okA,ia]=ismember(W.tolA_pct,d); [okB,ib]=ismember(W.tolB_pct,d);
    assert(all(okA&okB));
    check=max(abs(z(sub2ind(size(z),ia,ib))-W.nativeCV_mrad));
    assert(check<1e-11);
    err=abs(z-q.trueCV_mrad);
    fullErr=abs(z-q.trueCV_mrad-a.rawAAFdiff6800_mrad-b.rawAAFdiff6800_mrad');
    silent=(a.alarmFrames==0)&(b.alarmFrames'==0);
    for tol=[.05 .15 .25 1 2 5]
        mask=(abs(d)<=tol)&(abs(d')<=tol);
        C{end+1}=struct('nominal_kHz',fc,'tol_pct',tol,'derivedGridPoints',nnz(mask),...
            'worstCV_mrad',max(err(mask)),'worstCVplusAAF_mrad',max(fullErr(mask)),...
            'phasePass',nnz(mask&err<.05),'cleanPass',nnz(mask&err<.05&silent),...
            'factorizationCheck_mrad',check); %#ok<AGROW>
    end
end
G=struct2table([C{:}]); writetable(G,fullfile(dest,'aaf95_joint_grid.csv'));
q=V(V.pattern=="nominal"&V.nominal_kHz==200,:); assert(height(q)==1);
assert(height(R)==27 && height(B)==9 && height(H)==3 && numel(unique(H.chain))==3);
assert(all(H.samples==27200 & H.flagMismatch==0 & H.decoded4Mismatch==0 & H.maxVoltDiff<1e-12));
assert(all(R.frames==3740) && all(abs(R.tempEnd_C-(R.temp0_C+2.2*R.tempSlope_C_s))<1e-6));
assert(all(isfinite(R.corrected_urad_s))&&all(R.energyMin>0)&&all(isfinite(R.energyMax)));
for k=1:3
    trial=R(R.profile==k,:);
    assert(numel(unique(trial.seed))==1&&numel(unique(trial.tempSlope_C_s))==1&&numel(unique(trial.temp0_C))==1);
    for arm=1:3
        rows=sortrows(trial(trial.arm==arm,:),'rateTruth_urad_s');
        z=B(B.profile==k&B.arm==arm,:);
        assert(height(z)==1&&all(rows.chain==z.chain)&&z.chain==H.chain(arm));
        assert(isequal(rows.rateTruth_urad_s(:)',[-10 0 10]));
        assert(abs(z.zero_urad_s-rows.corrected_urad_s(2))<1e-10);
        pct=5*(rows.corrected_urad_s(3)-rows.corrected_urad_s(1))-100;
        assert(abs(z.scaleError_pct-pct)<1e-9 && z.clips==sum(rows.clips));
        assert((abs(z.zero_urad_s)<=2)==z.zeroWithin2 && (abs(pct)<=2)==z.scaleWithin2pct);
    end
end
S=struct('track','95-C','nativeCases',height(V),'nativeActiveFrames',sum(V.validFrames),...
    'nativeResetFrames',height(V),'maxContinuousError',max(V.nativeMaxContErr),...
    'discreteDifferences',sum(V.nativeDiscDiff),'archived94_mrad',q.arch94_nominal_mrad,...
    'nominal200_mrad',q.diffErrEnd_mrad,'nominal200Pass',logical(q.phasePass),...
    'phasePassCases',nnz(V.phasePass),'phasePassNoAlarmCases',nnz(V.cleanPass),...
    'allSweptPass',all(V.cleanPass),'mode1Trials',height(R),'mode1Frames',sum(R.frames),...
    'budgetGroups',height(B),'mode1ZeroWithin2',nnz(B.zeroWithin2),...
    'mode1ScaleWithin2pct',nnz(B.scaleWithin2pct),'mode1JointWithin2',nnz(B.zeroWithin2&B.scaleWithin2pct),...
    'mode1Clips',sum(B.clips),'benchSamples',sum(H.samples),'benchMaxDiff_V',max(H.maxVoltDiff),...
    'mode1BudgetComplete',true,'directionAssessed',false,'hardwareValidated',false);
fid=fopen(fullfile(dest,'aaf95_review.json'),'w','n','UTF-8'); assert(fid>0);
cleanup=onCleanup(@()fclose(fid)); fprintf(fid,'%s\n',jsonencode(S,'PrettyPrint',true));
end
