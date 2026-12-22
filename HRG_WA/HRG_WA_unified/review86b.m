function result=review86b(folder)
% 快速复核第86B号归档证据（短脉冲伸缩累积相位 + 首包审慎保持 + 双层三源共同失效防护 + 原生核对）。
if nargin<1,folder=fullfile(fileparts(mfilename('fullpath')),'tests');end
get=@(n)jsondecode(fileread(fullfile(folder,[n '.json'])));
tab=@(n)readtable(fullfile(folder,[n '.csv']));

A=get('strictAll86b');
assert(A.count>=50 && A.forbidden+A.matrix_gains+A.non_scalar==0);
models={A.models.name};
assert(all(ismember({'WA86B_TriWitness','WA_Guard_Nav86B'},models)),'缺少 86B 原生模型');

B=get('bound86b_summary');H=B.holdout;W=B.weakAngles;
U=tab('bound86b_holdout');S=tab('bound86b_fault');
assert(height(U)==144 && height(S)==11 && H.pairs==H.covered && B.trackOverrun==0);
assert(H.newWrong==0 && H.noUGranted==0 && H.noUWritten==0 && H.jointFault==0);
assert(H.newBadUse<=12 && W.newBadUse==0 && H.newMiss<=H.oldMiss-30);
assert(S.newWrong(strcmp(S.kind,'shared'))==0 && S.newBadUse(strcmp(S.kind,'shared'))==0 && S.jointFault(strcmp(S.kind,'shared'))==8);
assert(S.newWrong(strcmp(S.kind,'shared_with_W3'))==0 && S.triReason5(strcmp(S.kind,'shared_with_W3'))==8);
assert(S.newWrong(strcmp(S.kind,'shared_slow_ramp_W3'))==0 && S.triReason5(strcmp(S.kind,'shared_slow_ramp_W3'))==8);
assert(B.nativeFrames==387600 && sum([B.native.discrete])==0 && max([B.native.continuous])<1e-8);
assert(sum([B.triNative.discrete])==0 && max([B.triNative.continuous])<1e-12);

result=struct('nativeFrames',B.nativeFrames,'pairsCovered',H.covered,...
    'oldMiss',H.oldMiss,'newMiss',H.newMiss,'oldBadUse',H.oldBadUse,'newBadUse',H.newBadUse,...
    'weakOldBadUse',W.oldBadUse,'weakNewBadUse',W.newBadUse,...
    'newCorrect',H.newCorrect,'newWrong',H.newWrong,'newCleanExtra',H.newCleanExtra,...
    'sharedWrong',S.newWrong(strcmp(S.kind,'shared')),...
    'sharedW3Tri5',S.triReason5(strcmp(S.kind,'shared_with_W3')),...
    'dualRateMatchedDet',B.dualRateBoundary(2).detectionRate);
disp(result);
end
