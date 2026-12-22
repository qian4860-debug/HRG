function allpass86_graph(g,fs)
% H(z) = (a+z^-1)/(1+a*z^-1)，系数由帧率设计支路产生，按载波采样率保持。
g.input({'cv','apCoeff'});
g.delay('Xz',1/fs);g.wire('cv','Xz');g.delay('Yz',1/fs);
g.sum('Difference','+-','cv','Yz');g.prod('Weighted','Difference','apCoeff');
g.sum('AllPass','++','Xz','Weighted');g.wire('AllPass','Yz');
g.output({'y'},{'AllPass'});
end
