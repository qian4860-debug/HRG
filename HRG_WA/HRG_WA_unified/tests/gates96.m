function z=gates96(x)
% 热资格的独立回放，四项快门在 340 帧内必须连续有效。
r=x.r;p=x.p;t=r.t;dph=diff([0;r.phi2]);
fc=1700/(4*pi)*atan2(sin(dph),cos(dph))+p.splitCal/2*cos(r.az-.74)./sqrt(max(.5,1-r.s3.^2));
a=sqrt(max(0,r.E));n=numel(a);I=(1:n)';
z=table(t,a,fc,r.s3,r.q86,r.temp86,r.thermalOK,x.mp.pilotValid,x.angleValid,x.motion,r.ap86,r.predC,...
 'VariableNames',{'t','amp','fc','s3','q','temp','thermal','pilot','angle','motion','ap','pred'});
z.badAmp=a<.96|a>1.04;z.badBand=abs(fc)>15;z.badS3=abs(r.s3)>.08;z.badQ=r.q86<18000|r.q86>38000;
z.badT=r.temp86< -41|r.temp86>86;z.run=I-cummax(I.*(z.badAmp | z.badBand | z.badS3));
z.replay=z.run>=340 & ~z.badQ & ~z.badT;z.diff=z.replay~=logical(r.thermalOK);
end
