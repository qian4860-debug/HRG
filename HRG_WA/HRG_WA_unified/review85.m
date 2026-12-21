function result=review85()
% 核对双精度模型、原生扫参、串联导航与失配反例。独立检查证据完整性，不用物理门限筛选报告。
tests=fullfile(fileparts(mfilename('fullpath')),'tests');
get=@(name)jsondecode(fileread(fullfile(tests,[name '.json'])));
a=get('strict85');r=get('carrier85');v=get('carrier85_match');l=get('navigation85');h=get('head85');
c=get('calibrate85');q=get('feedthrough85');
T=readtable(fullfile(tests,'carrier85_cases.csv'));z=readtable(fullfile(tests,'navigation85.csv'));
limits=readtable(fullfile(tests,'limits85.csv'));challenge=readtable(fullfile(tests,'transfer85.csv'));
assert(a.count>=27 && a.non_scalar+a.matrix_gains+a.forbidden==0);
assert(v.passed && numel(v.checks)==3 && max([v.checks.maximum])<1e-8);
assert(h.ticks==230400 && max([h.checks.motionError])<1e-7);
assert(r.runs==height(T) && sum(T.frames)*3200==r.ticks && numel(q.rows)==9 && numel(c.cases)==8);
assert(height(limits)==22 && height(challenge)==6 && l.runs*2==height(z));
assert(l.different==0 && l.carrierMaxAbs<1e-8 && l.maxAbs<1e-7);
for j=1:3
    f=z.mode==j & z.localFit==1;d=l.modes(j);a1=r.response(j);
    assert(nnz(f)==3 && max(abs(z.slope_urad_s(f)-d.rates(:)))<1e-9);
    assert(d.same==sum(z.same(f)) && d.reverse==sum(z.reverse(f)) && d.staticBad==sum(z.staticBad(f)));
    assert(abs(d.differentialError_pct-100*abs((d.rates(3)-d.rates(1))/20-1))<1e-10);
    P=readtable(fullfile(tests,sprintf('PSD85_mode%d.csv',j)));
    A=readtable(fullfile(tests,sprintf('Allan85_mode%d.csv',j)));
    assert(height(P)==257 && height(A)==9 && all(A.pairs==2551-2*round(A.tau_s*1700)));
    b=T.mode==j & T.arm==2 & T.run<=9;
    rows(j)=struct('mode',j,'start_ms',max(T.startup_ms(b)),'clips',sum(T.clips(b)),...
        'rawZero_urad_s',a1.rates_urad_s(2),'fitZero_urad_s',d.zero_urad_s,...
        'rawScaleError_pct',a1.scaleError_pct,'fitScaleError_pct',d.differentialError_pct,...
        'same_pct',100*d.same/d.moving,'reverse',d.reverse,'staticBad',d.staticBad); %#ok<AGROW>
end
result=struct2table(rows);disp(result);
fprintf('Out of envelope: %d failed amplitude settlements, %d motionless tests with nonzero direction.\n',...
    nnz(isnan(limits.settled_ms)),nnz(challenge.wrongStill));
end
