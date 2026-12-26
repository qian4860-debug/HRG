function [p,m]=old91(id,j)
% 审核 #90 三个成组工况和 #89 45°。只跑原有 SLX。
m='WA90_NonMux_Joint';
switch id
    case 1,p=base91(2,'elec',1,25,45,j,0,.05,1,0,-.17,0,0);
    case 2,p=base91(2,'elec',1,25,39.375,j,9000,.05,1,0,-.17,0,0);
    case 3,p=base91(2,'elec',1,-30,22.5,j,9502,.05,1,20,-.17,0,0);
    case 4,[p,~,m]=case89(30,j);
    otherwise,error('Unknown audit trial');
end
end
