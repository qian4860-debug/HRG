function [ok,reason,legacy]=health85b(cm,cv,ct,packet,t1,count,cmd,resp)
% 复用84C计数、通信、锁定、自检和幅值门。只重算第6号活动度，保留旧码供并排比较。
[ok,legacy]=health84c(cm,cv,ct,packet,t1,count,cmd,resp);reason=legacy;
last=-1;oldCmd=0;prev=0;priorDelta=0;past=false;pair=false;score=0;armed=false;
for i=reshape(find(packet==1),1,[])
    gap=last>=0 && t1(i)-last~=425;
    fresh=cv(i)==1 && ct(i)==t1(i) && abs(cm(i))<=900;
    use=fresh && past && ~gap;
    armed=armed || count(i)~=-1 || cmd(i)~=0 || resp(i)~=0;
    pilot=abs(cmd(i))>=.06 && abs(cmd(i))<=.20 && (gap || abs(cmd(i)-oldCmd)>.02);
    match=abs((resp(i)-cm(i))-cmd(i))<=.003;
    delta=cm(i)-prev;
    explained=pair && armed && pilot && match && abs(delta)<=4 && abs(delta-priorDelta)<=.08;
    if ~use,score=0;
    elseif abs(delta)>.08 && ~explained,score=min(13,score+3);
    else,score=max(0,score-1);
    end
    if legacy(i)==0 || legacy(i)==6
        ok(i)=double(score<10);reason(i)=6*double(score>=10);
    end
    past=fresh;pair=use;priorDelta=delta;prev=cm(i);last=t1(i);oldCmd=cmd(i);
end
end
