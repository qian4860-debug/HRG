function r=waTempSweep(tempC,fHz,useParallel)
% 在 C/V 伪电阻行为假设下扫描环境温度。其余表头参数不随温度改变。
if nargin<1||isempty(tempC),tempC=[-40 25 85];end
if nargin<2,fHz=6800;end
if nargin<3,useParallel=false;end
r=waParamSweep(fHz,tempC,useParallel);
end
