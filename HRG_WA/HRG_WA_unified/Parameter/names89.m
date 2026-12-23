function a=names89(p)
a=names87(p);
for k={'alphaA','alphaB','betaA','betaB','repole','txA','txB','align','fixA','fixB','skewA','skewB','predict'}
    a.(['v89_' k{1}])=p.(k{1});
end
end
