function s=afe83_sub(parent,name,kind,pos,p)
% 第83号，构造普通子系统，仅使用独立实标量端口。单测图与整机调用同一段代码。
% 若需加载某一通道的器差，在生成时传入该通道 p，不能通过信号线注入配置。
if nargin<5,p=afeConvPara();end
s=[parent '/' name];
add_block('built-in/Subsystem',s,'Position',pos);
afe83_core(s,kind,p);
end
