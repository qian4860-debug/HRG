function [p,m,b]=case92(n,unit,id)
% 工况编号 1:40 静止，41:48 独立 ±40 标定，49:96 盲测。unit 仅作表头选择。
assert(ismember(n,[200 256]) && ismember(unit,[50 100]) && ismember(id,1:96));
ix=2;if unit==100,ix=29;end
[p,m]=case91(n,ix,0);p.lead=1;p.eqLead=1;p.apLead=1;
if id<=40
    j=mod(id-1,5)+1;beta=floor((id-1)/5)*11.25;
    rr=[0 20 -20 20 -20];pole=[0 0 0 .0006 -.0006];
    rate=rr(j);dk=pole(j);omega=0;seed=41000+id;
elseif id<=48
    beta=floor((id-41)/2)*22.5;rate=0;dk=0;
    omega=40*(2*mod(id-41,2)-1);seed=42000+floor((id-41)/2);
else
    g=floor((id-49)/3);k=floor(g/4)+1;j=mod(g,4)+1;
    angles=[5.625 39.375 53.4375 84.375];beta=angles(k);
    rr=[0 20 -20 10*(-1)^(k-1)];rate=rr(j);dk=-.0003*sign(rate)*(j==4);
    omega=10*(mod(id-49,3)-1);seed=43000+g;
end
p.seedOffset=seed;p.betaDeg=beta;p.tempC=25-1.7*rate;p.tempRate=rate;
p.omega=omega*1e-6;
% 实际 C/V 极点偏移，不调整表内 fcA0/fcB0。前导量测先于动态试验。
p.pa=p.pa*(1+dk);p.pb=p.pb*(1+dk);
b=struct('n',n,'unit',unit,'id',id,'beta',beta,'rate',rate,'omega',omega,'seed',seed,...
    'phase',pilot92(p),'pole',dk,'training',double(id<=48));
end
