function balance89(g,p)
% 角前复包络均衡。两个因果四拍均值串联，等价于1,2,3,4,3,2,1除16。
% 对四个角色/电子组合逐一配平零阶与一阶时矩。三帧延迟真实进入控制环。
T=p.frame*p.Ts;g.input({'ix','iy','qx','qy'});
g.block('Constant','On','Value','v87_equal');g.block('Constant','Relabel','Value','v87_label');
g.constant('one',1);g.block('Constant','warm','Value','7+v89_predict');g.delay('clock',T);g.sum('plus','++','clock','one');g.wire('plus','clock');
g.op('RelationalOperator','Ready',{'clock','warm'},'Operator','>=');
g.op('DataTypeConversion','Start',{'Ready'},'OutDataTypeStr','double');g.prod('use','Start','On');
for ph='iq'
    for axis='xy'
        k=[ph axis];other=[ph char('x'+'y'-axis)];
        g.op('Switch',['Flip' k],{other,'Relabel',k},'Threshold','.5');
    end
    for axis='xy'
        k=[ph axis];other=[ph char('x'+'y'-axis)];
        a=['Undo' k];g.op('Switch',a,{['Flip' other],'Relabel',['Flip' k]},'Threshold','.5');
        g.sub(['Centroid' k],@window,T);
        g.link(['Centroid' k],a);
        g.op('Gain',['Axis' k],{['Centroid' k]},'Gain',['v87_ref' upper(axis)],'Multiplication','Element-wise(K.*u)');
        g.op('Switch',['Read' k],{['Axis' k],'use',a},'Threshold','.5');
    end
end
g.output({'outIx','outIy','outQx','outQy'},{'Readix','Readiy','Readqx','Readqy'});
end
function window(g,T)
g.input({'u'});v='u';inputs={v};
for j=1:6
    d=['Z' num2str(j)];g.delay(d,T);g.wire(v,d);v=d;inputs{end+1}=d; %#ok<AGROW>
end
for j=1:3
    n=['Pair' num2str(j)];g.sum(n,'++',inputs{j},inputs{8-j});
    g.gain(['W' num2str(j)],n,j/16);
end
g.gain('W4',inputs{4},.25);g.sum('centred','++++','W1','W2','W3','W4');
    % 后验消融。4H[k]-3H[k-1] 保留四周期二重零点，低频一阶延时为零。
    g.delay('Previous',T);g.wire('centred','Previous');
    g.sum('Slope','+-','centred','Previous');g.gain('Lead','Slope',3);
    g.sum('Estimate','++','centred','Lead');
    g.block('Constant','Predict','Value','v89_predict');
    g.op('Switch','Choose',{'Estimate','Predict','centred'},'Threshold','.5');
    g.output({'v'},{'Choose'});
end
