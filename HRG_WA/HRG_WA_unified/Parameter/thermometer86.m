function k=thermometer86()
% 独立 C/V 导频幅比到共模频率的离线标定。运行时只使用幅比，不能补偿压强等非热源。
p=carrier85_params();a=afeConvPara();
d=(-65:60)';r=1+a.tempco*d;z=exp(-2*pi*a.fcv*p.Ts./r);
v=abs(r.*(1-z)./(1-z*exp(-2i*pi*p.f0*p.Ts)));
k=polyfit(v/v(d==0)-1,1000*(p.dfHz+p.f0*p.tempSlope*d),6);
end
