function list=plan96(includeExploration)
if nargin<1,includeExploration=false;end
% 同一条目中的温度、速率和 Q 只进入被测表头。重建和评分共用工况键。
list={};
for j=1:2
 q=30000-6000*(j-1);
 for arm=1:3,add(j,'A',50,1,0,85,0,q,6,arm,0);end
 for r=-1:1,add(j,'H',50,1,r,85,0,q,6,3,3);end
 for slope=[-20 -10 10 20]
    add(j+4,'D',50,1,0,-40+125*(slope<0),slope,q,125/abs(slope),3,3);
 end
 unit=50*j;
 for g=[1 6]
    for cal=1:3
        for r=-1:1,add(j+2,'B',unit,g,r,25,0,30000,2.2,3,cal);end
    end
 end
 for g=[7 9]
    for r=-1:1,add(j,'C',unit,g,r,25-17*(g==9),10*(g==9),30000,2.2,3,3);end
 end
 for g=[11 12],add(j+4,'E',unit,g,1,25,0,30000,8.6,3,3);end
end
% 补充探索仅改变全通路径。单独批号，禁止替换冻结的 H 组。
if includeExploration
 for n=1:2
    for r=-1:1,add(6+n,'X',50,1,r,85,0,30000-6000*(n-1),6,1,3);end
 end
end
list=struct2table([list{:}]);assert(height(list)==72+6*includeExploration && numel(unique(list.name))==height(list));
    function add(batch,stage,unit,g,j,T,slope,Q,seconds,arm,cal)
       name=sprintf('%s_u%d_g%d_j%d_q%d_t%d_a%d_c%d',stage,unit,g,j,Q,slope,arm,cal);
       list{end+1}=struct('name',string(name),'batch',batch,'stage',string(stage),'unit',unit,'g',g,'j',j,...
           'T',T,'slope',slope,'Q',Q,'frames',round(1700*seconds),'arm',arm,'cal',cal);
    end
end
