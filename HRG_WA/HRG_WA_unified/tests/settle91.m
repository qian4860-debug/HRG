function B=settle91(dest)
% 端点半 LSB 判据。假设满幅归一化阶跃的单实极点衰减，独立于载波整窗仿真。
if nargin<1,dest=fileparts(mfilename('fullpath'));end
rows={};cv={};L=17*log(2);
for n=[200 256 800]
    p=case91(n,2,0);a=afe91(p);
    assert(a.latency==5 && a.bitsADC==16 && a.bitsDAC==16);
    for tau=[20e-9 100e-9 1e-6/L 2e-6/L]
        k=ceil(L*tau/p.Ts);
        rows{end+1}=struct('n',n,'fs',p.fs,'period_ns',1e9*p.Ts,'adc_us',5e6*p.Ts,...
            'tau_ns',1e9*tau,'settle_ns',1e9*L*tau,'periods',k,'endLSB',65536*exp(-p.Ts/tau),...
            'onePeriod',double(k==1),'maxTau_ns',1e9*p.Ts/L); %#ok<AGROW>
    end
    for T=[-40 25 85]
        fc=[p.pa p.pb]./(1+([.002+p.tc .002-p.tc])*(T-25));
        for i=1:2
            tau=1/(2*pi*fc(i));guard=(a.bleedEnd-a.driveEnd)*p.Ts;
            cv{end+1}=struct('n',n,'tempC',T,'channel',i,'fc_Hz',fc(i),'half_us',L*tau*1e6,...
                'guard_us',guard*1e6,'guardLSB',65536*exp(-guard/tau),...
                'guardPass',double(guard>=tau*L),'lateLSB',65536*exp(-(a.validStart-a.driveEnd)*p.Ts/tau)); %#ok<AGROW>
        end
    end
end
B=struct2table([rows{:}]);writetable(B,fullfile(dest,'settle91.csv'));
writetable(struct2table([cv{:}]),fullfile(dest,'cv91.csv'));
% 独立校验连续有效门的冷启动和失效后重置。
x=(0:999)'/1700;ok=ones(1000,1);ok(500)=0;
[y,on]=lead91_ref(x,ok,1);I=logical(on);
assert(isequal(find(diff([0;on])>0),[171;671]) && ~on(500));
assert(max(abs(y(I)-x(I)-.1))<1e-12 && all(y(~I)==x(~I)));
end
