function a=names87(p)
% 静态标量，所有时变切换均由图内整数拍计数产生。
a=names85(p);
if isfield(p,'level'),a.v88_level=p.level;end
for k={'gA','gB','dA','dB','pa','pb','tc','cross','role','equal','binary','label','refX','refY','taper','stopSwap'}
    a.(['v87_' k{1}])=p.(k{1});
end
end
