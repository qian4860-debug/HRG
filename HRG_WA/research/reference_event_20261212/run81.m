function Y=run81(s)
% 在相同接口下把 MATLAB 25 路标量输出排成列，供逐帧比较，真值不进入算法。
c=cell(1,25);
[c{:}]=split81_estimate(s.az,s.s3,s.phi2,s.fRef,s.refValidIn,s.rawAng,...
    s.refStrobe,s.refSeq,s.refT0,s.refT1,s.sourceStatus,s.cal);
Y=double([c{:}]);
end
