function a=names91(p)
a=names90(p);
for k={'lead','apLead','eqLead','splitCal','slopeCal','decay','area'}
    a.(['v91_' k{1}])=p.(k{1});
end
end
