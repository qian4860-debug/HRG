function c=probe89_config(key,temp)
% 隔离台架的被测件。仅供生成电流回读、建图及事后评分，估计函数无此输入。
assert(ismember(string(key),["sym" "pole" "elec" "skew"]));
p=params87(7*ismember(string(key),["elec" "skew"]),2);
if strcmp(key,'pole'),p.pa=18500;p.pb=21500;end
a=afeConvPara();assert(a.fs==5440000 && a.Rcv==1e6 && a.latency==5);
r=1+(a.tempco+[p.tc -p.tc])*(temp-25);
c.f=[p.pa p.pb]./r;c.g=[p.gA p.gB].*r;c.tx=[p.dA p.dB];
c.delay=[a.latency a.latency+2*strcmp(key,'skew')];
c.sigma=p.adcRms;
end
