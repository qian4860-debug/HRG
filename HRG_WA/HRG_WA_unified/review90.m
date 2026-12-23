function r=review90()
% 第90号快速只读复核入口：验证协议、74 份 SLX 零总线严审、58 路整机 0 离散差及五大路线核心门禁。
root=fileparts(mfilename('fullpath'));
tests=fullfile(root,'tests');
st=jsondecode(fileread(fullfile(tests,'strictAll90.json')));
assert(st.forbidden==0 && st.matrix_gains==0 && st.non_scalar==0 && st.count>=74,'全仓严审未通过');
J=readtable(fullfile(tests,'pairs90_joint.csv'),'TextType','string');
Th=readtable(fullfile(tests,'thermal90_ramps.csv'),'TextType','string');
M=readtable(fullfile(tests,'mimo90_closedloop.csv'),'TextType','string');
L=readtable(fullfile(tests,'linked90.csv'),'TextType','string');
O87=readtable(fullfile(tests,'results90_87opt.csv'),'TextType','string');
O88=readtable(fullfile(tests,'results90_88opt.csv'),'TextType','string');
assert(sum(L.neq(L.discrete==1))==0 && max(L.maxAbs(L.discrete==0))<1e-7,'58路联调对拍未过');

m2Tr=J(J.group=="M2_train8",:);
m2Bl=J(J.group=="M2_blind8",:);
m1=J(startsWith(J.group,"M1_"),:);
m3=J(J.group=="M3_fullAngle" | J.group=="M3_blindOdd",:);
tOn=Th(Th.group=="T2_static_on" | Th.group=="T2_ramp_dyn1",:);
mimoOn=M(M.group=="T3_dec1",:);

r=struct( ...
    'models',st.count,'blocks',st.blocks,'ports',st.ports, ...
    'M2_train8_pass',sum(m2Tr.pass),'M2_train8_maxZero',max(abs(m2Tr.zero)), ...
    'M2_blind8_pass',sum(m2Bl.pass),'M2_blind8_maxZero',max(abs(m2Bl.zero)), ...
    'M1_pass',sum(m1.pass),'M1_total',height(m1), ...
    'M3_pass',sum(m3.pass),'M3_total',height(m3), ...
    'T2_pass',sum(tOn.pass),'T2_total',height(tOn), ...
    'T3_mimo_pass',sum(mimoOn.pass),'T3_mimo_total',height(mimoOn), ...
    'navDiscDiff',sum(L.neq(L.discrete==1)),'navContMax',max(L.maxAbs(L.discrete==0)), ...
    'Opt87_pass',sum(O87.pass),'Opt88_pass',sum(O88.pass));
disp(r);
end
